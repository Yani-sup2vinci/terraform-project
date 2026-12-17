# Modele de lancement (Launch Template) pour les serveurs web
resource "aws_launch_template" "app_lt" {
  name_prefix   = "university-app-lt-"
  image_id      = data.aws_ami.ubuntu.id
  instance_type = var.instance_type
  key_name      = var.key_name

  iam_instance_profile {
    name = var.lab_instance_profile
  }

  monitoring {
    enabled = true
  }

  network_interfaces {
    associate_public_ip_address = true
    security_groups             = [aws_security_group.app_sg.id]
  }

  # IMDSv2 + 2 sauts : le conteneur peut obtenir les identifiants du role IAM (lecture du secret)
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  # Phase 5 : les instances lancent l'image Docker stockee dans ECR (meme script que l'EC2 Docker).
  # Le pipeline CI/CD pousse le tag "latest" puis renouvelle les instances de l'ASG :
  # chaque nouvelle instance telecharge la derniere image au demarrage.
  user_data = base64encode(templatefile("${path.module}/UserdataScript-docker.sh", {
    region    = var.aws_region
    registry  = split("/", aws_ecr_repository.app.repository_url)[0]
    image_url = "${aws_ecr_repository.app.repository_url}:${var.image_tag}"
  }))

  # Le secret RDS doit exister AVANT le lancement des instances
  depends_on = [aws_secretsmanager_secret_version.db]

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name = "university-app-asg-instance"
    }
  }
}

# Groupe Auto Scaling Multi-AZ relie au Load Balancer
resource "aws_autoscaling_group" "app_asg" {
  name                      = "university-app-asg"
  min_size                  = var.asg_min_size
  max_size                  = var.asg_max_size
  desired_capacity          = var.asg_desired_capacity
  vpc_zone_identifier       = aws_subnet.public_subnet[*].id
  target_group_arns         = [aws_lb_target_group.app_tg.arn]
  health_check_type         = "ELB"
  health_check_grace_period = 480 # installer Docker + telecharger l'image : 3 a 5 min sur une t2.micro

  launch_template {
    id = aws_launch_template.app_lt.id
    # Numero de version explicite (pas "$Latest") : le plan montre quand l'ASG passe a une
    # nouvelle version du launch template (les nouvelles instances l'utilisent)
    version = aws_launch_template.app_lt.latest_version
  }

  # Phase 5 : quand le nombre d'instances diminue, supprimer d'abord les instances
  # d'une ancienne version du launch template, puis les plus anciennes.
  # Le pipeline s'en sert pour deployer : il double le nombre d'instances (les nouvelles
  # lancent la nouvelle image), attend qu'elles soient saines, puis revient au nombre
  # initial -> ce sont les anciennes instances qui sont supprimees.
  # (AWS Academy interdit "instance refresh" : StartInstanceRefresh est bloque par une SCP)
  termination_policies = ["OldestLaunchTemplate", "OldestInstance"]

  tag {
    key                 = "Name"
    value               = "university-app-asg"
    propagate_at_launch = true
  }
}

# Politique de mise a l'echelle automatique sur le CPU (declenchee par le test de charge)
resource "aws_autoscaling_policy" "cpu_target_tracking" {
  name                   = "university-cpu-target-tracking"
  autoscaling_group_name = aws_autoscaling_group.app_asg.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = 50.0
  }
}