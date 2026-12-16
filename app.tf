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

  user_data = filebase64("${path.module}/UserdataScript-phase-3.sh")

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
  health_check_grace_period = 300

  launch_template {
    id      = aws_launch_template.app_lt.id
    version = "$Latest"
  }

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