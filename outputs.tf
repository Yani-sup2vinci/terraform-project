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