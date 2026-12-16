output "vpc_id" {
  description = "ID du VPC cree"
  value       = aws_vpc.poc_vpc.id
}

output "alb_dns_name" {
  description = "Nom DNS de l'Application Load Balancer"
  value       = aws_lb.app_alb.dns_name
}

output "app_url" {
  description = "URL publique de l'application web (Phase 3)"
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