# Phase 7 : surveillance avec CloudWatch (alarmes, metriques tirees des logs, tableau de bord)
# Les logs du conteneur sont deja envoyes dans /ecs/university-students-app (ecs.tf).

# --- Notifications ---
resource "aws_sns_topic" "alerts" {
  name = "university-alerts"
}

# Abonnement e-mail (facultatif) : la personne doit cliquer sur le lien de confirmation recu
resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# --- Metrique tiree des logs : nombre d'erreurs de l'application ---
resource "aws_cloudwatch_log_metric_filter" "app_errors" {
  name           = "university-app-errors"
  log_group_name = aws_cloudwatch_log_group.app.name
  pattern        = "?\"Error\" ?\"error:\" ?\"echec\""

  metric_transformation {
    name          = "AppErrors"
    namespace     = "University/App"
    value         = "1"
    default_value = "0"
  }
}

# --- Alarmes ---
locals {
  alb_dims = {
    LoadBalancer = aws_lb.app_alb.arn_suffix
  }
  tg_dims = {
    LoadBalancer = aws_lb.app_alb.arn_suffix
    TargetGroup  = aws_lb_target_group.app_tg.arn_suffix
  }

  alarms = {
    alb-5xx = {
      description = "L'application renvoie des erreurs 5xx"
      namespace   = "AWS/ApplicationELB"
      metric      = "HTTPCode_Target_5XX_Count"
      dimensions  = local.alb_dims
      statistic   = "Sum"
      operator    = "GreaterThanOrEqualToThreshold"
      threshold   = 5
      periods     = 1
    }
    cibles-non-saines = {
      description = "Au moins une cible de l'ALB n'est pas saine"
      namespace   = "AWS/ApplicationELB"
      metric      = "UnHealthyHostCount"
      dimensions  = local.tg_dims
      statistic   = "Maximum"
      operator    = "GreaterThanOrEqualToThreshold"
      threshold   = 1
      periods     = 2
    }
    latence-elevee = {
      description = "Temps de reponse moyen superieur a 1 s"
      namespace   = "AWS/ApplicationELB"
      metric      = "TargetResponseTime"
      dimensions  = local.alb_dims
      statistic   = "Average"
      operator    = "GreaterThanThreshold"
      threshold   = 1
      periods     = 2
    }
    cpu-instances = {
      description = "CPU moyen des instances ECS superieur a 80 %"
      namespace   = "AWS/EC2"
      metric      = "CPUUtilization"
      dimensions  = { AutoScalingGroupName = aws_autoscaling_group.ecs_asg.name }
      statistic   = "Average"
      operator    = "GreaterThanThreshold"
      threshold   = 80
      periods     = 2
    }
    rds-cpu = {
      description = "CPU de RDS superieur a 80 %"
      namespace   = "AWS/RDS"
      metric      = "CPUUtilization"
      dimensions  = { DBInstanceIdentifier = aws_db_instance.students.identifier }
      statistic   = "Average"
      operator    = "GreaterThanThreshold"
      threshold   = 80
      periods     = 2
    }
    # db.t3.micro : environ 60 connexions maximum, et l'app ne ferme jamais les siennes
    rds-connexions = {
      description = "Trop de connexions ouvertes sur RDS (limite proche)"
      namespace   = "AWS/RDS"
      metric      = "DatabaseConnections"
      dimensions  = { DBInstanceIdentifier = aws_db_instance.students.identifier }
      statistic   = "Maximum"
      operator    = "GreaterThanThreshold"
      threshold   = 45
      periods     = 1
    }
    rds-stockage = {
      description = "Moins de 2 Go d'espace libre sur RDS"
      namespace   = "AWS/RDS"
      metric      = "FreeStorageSpace"
      dimensions  = { DBInstanceIdentifier = aws_db_instance.students.identifier }
      statistic   = "Minimum"
      operator    = "LessThanThreshold"
      threshold   = 2147483648
      periods     = 1
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "this" {
  for_each = local.alarms

  alarm_name          = "university-${each.key}"
  alarm_description   = each.value.description
  namespace           = each.value.namespace
  metric_name         = each.value.metric
  dimensions          = each.value.dimensions
  statistic           = each.value.statistic
  comparison_operator = each.value.operator
  threshold           = each.value.threshold
  period              = 300
  evaluation_periods  = each.value.periods
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]
}

# Alarme sur les erreurs trouvees dans les logs de l'application
resource "aws_cloudwatch_metric_alarm" "app_errors" {
  alarm_name          = "university-erreurs-application"
  alarm_description   = "Des erreurs apparaissent dans les logs de l'application"
  namespace           = "University/App"
  metric_name         = aws_cloudwatch_log_metric_filter.app_errors.metric_transformation[0].name
  statistic           = "Sum"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 5
  period              = 300
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]
}

# --- Tableau de bord ---
resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = "university-dashboard"

  dashboard_body = jsonencode({
    widgets = [
      {
        type = "metric", x = 0, y = 0, width = 12, height = 6
        properties = {
          title  = "Requetes et erreurs 5xx (ALB)"
          region = var.aws_region
          stat   = "Sum"
          period = 60
          metrics = [
            ["AWS/ApplicationELB", "RequestCount", "LoadBalancer", aws_lb.app_alb.arn_suffix],
            ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "LoadBalancer", aws_lb.app_alb.arn_suffix],
          ]
        }
      },
      {
        type = "metric", x = 12, y = 0, width = 12, height = 6
        properties = {
          title  = "Temps de reponse (s)"
          region = var.aws_region
          period = 60
          metrics = [
            ["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", aws_lb.app_alb.arn_suffix, { stat = "Average" }],
            ["...", { stat = "p95" }],
          ]
        }
      },
      {
        type = "metric", x = 0, y = 6, width = 8, height = 6
        properties = {
          title  = "Cibles saines / non saines"
          region = var.aws_region
          stat   = "Maximum"
          period = 60
          metrics = [
            ["AWS/ApplicationELB", "HealthyHostCount", "TargetGroup", aws_lb_target_group.app_tg.arn_suffix, "LoadBalancer", aws_lb.app_alb.arn_suffix],
            ["AWS/ApplicationELB", "UnHealthyHostCount", "TargetGroup", aws_lb_target_group.app_tg.arn_suffix, "LoadBalancer", aws_lb.app_alb.arn_suffix],
          ]
        }
      },
      {
        type = "metric", x = 8, y = 6, width = 8, height = 6
        properties = {
          title  = "CPU des instances ECS (%)"
          region = var.aws_region
          stat   = "Average"
          period = 60
          metrics = [
            ["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", aws_autoscaling_group.ecs_asg.name],
          ]
        }
      },
      {
        type = "metric", x = 16, y = 6, width = 8, height = 6
        properties = {
          title  = "RDS : CPU (%) et connexions"
          region = var.aws_region
          period = 60
          metrics = [
            ["AWS/RDS", "CPUUtilization", "DBInstanceIdentifier", aws_db_instance.students.identifier, { stat = "Average" }],
            ["AWS/RDS", "DatabaseConnections", "DBInstanceIdentifier", aws_db_instance.students.identifier, { stat = "Maximum", yAxis = "right" }],
          ]
        }
      },
      {
        type = "metric", x = 0, y = 12, width = 12, height = 6
        properties = {
          title  = "Erreurs dans les logs de l'application"
          region = var.aws_region
          stat   = "Sum"
          period = 60
          metrics = [
            ["University/App", "AppErrors"],
          ]
        }
      },
      {
        type = "alarm", x = 12, y = 12, width = 12, height = 6
        properties = {
          title = "Etat des alarmes"
          alarms = concat(
            [for a in aws_cloudwatch_metric_alarm.this : a.arn],
            [aws_cloudwatch_metric_alarm.app_errors.arn],
          )
        }
      },
      {
        type = "log", x = 0, y = 18, width = 24, height = 8
        properties = {
          title  = "Derniers logs de l'application"
          region = var.aws_region
          view   = "table"
          query  = "SOURCE '${aws_cloudwatch_log_group.app.name}' | fields @timestamp, @message | sort @timestamp desc | limit 50"
        }
      },
    ]
  })
}
