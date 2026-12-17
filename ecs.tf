# Phase 6 : orchestrateur de conteneurs Amazon ECS (type de lancement EC2)
#
#   Cluster ECS  <-- instances EC2 (AMI ECS-optimized) gerees par un Auto Scaling Group
#   Service ECS  --> une tache (= le conteneur de l'app) par instance, derriere l'ALB
#
# Remplace le groupe Auto Scaling de la phase 3/5 (Ubuntu + script Docker) : ce n'est plus
# un script de demarrage qui lance Docker, c'est ECS qui decide quoi lancer et ou.

data "aws_caller_identity" "current" {}

locals {
  # AWS Academy interdit de creer des roles IAM : on reutilise LabRole (il fait confiance
  # a ec2 et ecs-tasks). Il sert de role d'execution (tirer l'image ECR, ecrire les logs)
  # et de role de la tache (lire le secret Mydbsecret).
  lab_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/LabRole"
}

# AMI Amazon Linux 2023 prevue pour ECS : l'agent ECS et Docker sont deja installes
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

# Journaux du conteneur (visibles dans CloudWatch Logs), conserves 7 jours pour limiter les couts
resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/university-students-app"
  retention_in_days = 7
}

# ---------------------------------------------------------------------------
# Instances du cluster
# ---------------------------------------------------------------------------

resource "aws_launch_template" "ecs_lt" {
  name_prefix   = "university-ecs-lt-"
  image_id      = data.aws_ami.ecs.id
  instance_type = var.instance_type
  key_name      = var.key_name

  iam_instance_profile {
    name = var.lab_instance_profile # LabInstanceProfile : l'agent ECS s'enregistre avec ce role
  }

  network_interfaces {
    associate_public_ip_address = true # pas de NAT Gateway : acces direct a ECR et a ECS
    security_groups             = [aws_security_group.app_sg.id]
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  # L'agent ECS rejoint le cluster. ECS_IMAGE_PULL_BEHAVIOR=always : a chaque demarrage de
  # tache, l'image "latest" est retelechargee, donc un nouveau deploiement prend la derniere version.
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

# Groupe Auto Scaling Multi-AZ des instances du cluster.
# Il n'est PAS relie a l'ALB : c'est le service ECS qui enregistre ses taches dans le target group.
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

# Mise a l'echelle : au-dessus de 50 % de CPU moyen, l'ASG ajoute une instance et ECS y place
# automatiquement une tache (service DAEMON)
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

# ---------------------------------------------------------------------------
# Application : definition de tache + service
# ---------------------------------------------------------------------------

resource "aws_ecs_task_definition" "app" {
  family                   = "university-students-app"
  requires_compatibilities = ["EC2"]
  network_mode             = "bridge"
  execution_role_arn       = local.lab_role_arn
  task_role_arn            = local.lab_role_arn # lecture du secret Mydbsecret (SDK dans le conteneur)

  container_definitions = jsonencode([
    {
      name              = "students-app"
      image             = "${aws_ecr_repository.app.repository_url}:${var.image_tag}"
      essential         = true
      memoryReservation = 256 # une t2.micro n'a que 1 Go : on reste modeste

      # port 80 de l'instance -> port 3000 du conteneur (comme en phase 4)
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

# Service DAEMON : exactement UNE tache par instance du cluster (le port 80 de l'hote ne peut
# servir qu'un seul conteneur). Les taches sont enregistrees dans le target group de l'ALB.
# Deploiement : ECS remplace les taches la moitie des instances a la fois, l'autre moitie
# continue de servir le site.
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
