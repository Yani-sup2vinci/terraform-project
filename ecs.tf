# Phase 6 : application orchestree par Amazon ECS (type EC2), a la place de l'ASG Ubuntu + Docker

data "aws_caller_identity" "current" {}

locals {
  # AWS Academy interdit de creer des roles IAM : on reutilise LabRole
  lab_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/LabRole"
}

# AMI Amazon Linux 2023 prevue pour ECS (agent ECS et Docker deja installes)
data "aws_ami" "ecs" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-ecs-hvm-*-x86_64"] # exclut les variantes GPU et Neuron
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
}

resource "aws_ecs_cluster" "main" {
  name = "university-cluster"

  tags = {
    Name = "university-cluster"
  }
}

# Journaux du conteneur (CloudWatch Logs)
resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/university-students-app"
  retention_in_days = 14 # phase 7 : 2 semaines pour analyser un incident (cout negligeable)
}

# --- Instances du cluster ---

resource "aws_launch_template" "ecs_lt" {
  name_prefix   = "university-ecs-lt-"
  image_id      = data.aws_ami.ecs.id
  instance_type = var.instance_type
  key_name      = var.key_name

  iam_instance_profile {
    name = var.lab_instance_profile
  }

  network_interfaces {
    associate_public_ip_address = true # pas de NAT Gateway
    security_groups             = [aws_security_group.app_sg.id]
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  # L'instance rejoint le cluster ; "always" = l'image latest est retelechargee a chaque deploiement
  user_data = base64encode(<<-EOT
    #!/bin/bash
    cat >> /etc/ecs/ecs.config <<EOF
    ECS_CLUSTER=${aws_ecs_cluster.main.name}
    ECS_IMAGE_PULL_BEHAVIOR=always
    EOF
  EOT
  )

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name = "university-ecs-instance"
    }
  }
}

# Auto Scaling Group des instances (non relie a l'ALB : c'est le service ECS qui s'en charge)
resource "aws_autoscaling_group" "ecs_asg" {
  name                = "university-ecs-asg"
  min_size            = var.asg_min_size
  max_size            = var.asg_max_size
  desired_capacity    = var.asg_desired_capacity
  vpc_zone_identifier = aws_subnet.public_subnet[*].id
  health_check_type   = "EC2"

  launch_template {
    id      = aws_launch_template.ecs_lt.id
    version = aws_launch_template.ecs_lt.latest_version
  }

  tag {
    key                 = "Name"
    value               = "university-ecs-instance"
    propagate_at_launch = true
  }
}

# Au-dessus de 50 % de CPU, l'ASG ajoute une instance et ECS y place une tache
resource "aws_autoscaling_policy" "cpu_target_tracking" {
  name                   = "university-cpu-target-tracking"
  autoscaling_group_name = aws_autoscaling_group.ecs_asg.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = 50.0
  }
}

# --- Application : definition de tache + service ---

resource "aws_ecs_task_definition" "app" {
  family                   = "university-students-app"
  requires_compatibilities = ["EC2"]
  network_mode             = "bridge"
  execution_role_arn       = local.lab_role_arn
  task_role_arn            = local.lab_role_arn # lecture du secret Mydbsecret

  container_definitions = jsonencode([
    {
      name              = "students-app"
      image             = "${aws_ecr_repository.app.repository_url}:${var.image_tag}"
      essential         = true
      memoryReservation = 256

      # port 80 de l'instance -> port 3000 du conteneur
      portMappings = [{
        containerPort = 3000
        hostPort      = 80
        protocol      = "tcp"
      }]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.app.name
          awslogs-region        = var.aws_region
          awslogs-stream-prefix = "app"
        }
      }
    }
  ])

  tags = {
    Name = "university-students-app"
  }
}

# Service DAEMON : une tache par instance, enregistree dans le target group de l'ALB.
# Au deploiement, ECS remplace les taches une moitie des instances a la fois.
resource "aws_ecs_service" "app" {
  name                = "university-students-service"
  cluster             = aws_ecs_cluster.main.id
  task_definition     = aws_ecs_task_definition.app.arn
  launch_type         = "EC2"
  scheduling_strategy = "DAEMON"

  deployment_minimum_healthy_percent = 50
  deployment_maximum_percent         = 100

  load_balancer {
    target_group_arn = aws_lb_target_group.app_tg.arn
    container_name   = "students-app"
    container_port   = 3000
  }

  # Le secret RDS et le listener doivent exister avant la premiere tache
  depends_on = [
    aws_lb_listener.http,
    aws_secretsmanager_secret_version.db,
    aws_autoscaling_group.ecs_asg,
  ]

  tags = {
    Name = "university-students-service"
  }
}
