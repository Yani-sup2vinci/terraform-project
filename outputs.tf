output "vpc_id" {
  description = "ID du VPC cree"
  value       = aws_vpc.poc_vpc.id
}

output "alb_dns_name" {
  description = "Nom DNS de l'Application Load Balancer"
  value       = aws_lb.app_alb.dns_name
}

output "app_url" {
  description = "URL publique de l application web (ALB, Phase 3)"
  value       = "http://${aws_lb.app_alb.dns_name}"
}

output "rds_address" {
  description = "Adresse de la base RDS"
  value       = aws_db_instance.students.address
}

output "secret_name" {
  description = "Nom du secret Secrets Manager"
  value       = aws_secretsmanager_secret.db.name
}

output "ecr_repository_url" {
  description = "URL du depot ECR (Phase 4)"
  value       = aws_ecr_repository.app.repository_url
}

output "docker_public_ip" {
  description = "IP publique de l'EC2 Docker (Phase 4)"
  value       = aws_instance.docker_server.public_ip
}

output "docker_url" {
  description = "URL de l'application conteneurisee (Phase 4)"
  value       = "http://${aws_instance.docker_server.public_ip}"
}

output "ecs_cluster_name" {
  description = "Nom du cluster ECS (Phase 6)"
  value       = aws_ecs_cluster.main.name
}

output "ecs_service_name" {
  description = "Nom du service ECS (Phase 6)"
  value       = aws_ecs_service.app.name
}


output "dashboard_url" {
  description = "Tableau de bord CloudWatch (Phase 7)"
  value       = "https://${var.aws_region}.console.aws.amazon.com/cloudwatch/home?region=${var.aws_region}#dashboards:name=${aws_cloudwatch_dashboard.main.dashboard_name}"
}

output "sns_topic_arn" {
  description = "Topic SNS des alertes (Phase 7)"
  value       = aws_sns_topic.alerts.arn
}
