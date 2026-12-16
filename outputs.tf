output "vpc_id" {
  description = "ID du VPC cree"
  value       = aws_vpc.poc_vpc.id
}

output "web_public_ip" {
  description = "Adresse IP publique de l'instance POC"
  value       = aws_instance.web_poc.public_ip
}

output "web_url" {
  description = "URL d'acces a l'application web"
  value       = "http://${aws_instance.web_poc.public_ip}"
}


output "app_public_ip" {
  description = "IP publique du serveur app (phase 2)"
  value       = aws_instance.app_server.public_ip
}

output "app_url" {
  description = "URL de l'application (phase 2)"
  value       = "http://${aws_instance.app_server.public_ip}"
}

output "rds_address" {
  description = "Adresse de la base RDS"
  value       = aws_db_instance.students.address
}

output "secret_name" {
  description = "Nom du secret Secrets Manager"
  value       = aws_secretsmanager_secret.db.name
}

output "phase1_private_ip" {
  description = "IP privee de l'EC2 phase 1"
  value       = aws_instance.web_poc.private_ip
}


output "ecr_repository_url" {
  description = "URL du depot ECR"
  value       = aws_ecr_repository.app.repository_url
}

output "docker_public_ip" {
  description = "IP publique de l'EC2 Docker (phase 4)"
  value       = aws_instance.docker_server.public_ip
}

output "docker_url" {
  description = "URL de l'application conteneurisee (phase 4)"
  value       = "http://${aws_instance.docker_server.public_ip}"
}
