# Phase 4 : EC2 qui lance l'application depuis l'image Docker (ECR)
resource "aws_instance" "docker_server" {
  ami                  = data.aws_ami.ubuntu.id
  instance_type        = var.instance_type
  key_name             = var.key_name
  subnet_id            = aws_subnet.public_subnet[0].id
  iam_instance_profile = var.lab_instance_profile # lire le secret + tirer l'image ECR

  # app_sg : acces a RDS (autorise par db_sg) + SSH ; docker_sg : HTTP public (docker_url)
  vpc_security_group_ids = [
    aws_security_group.app_sg.id,
    aws_security_group.docker_sg.id,
  ]

  # IMDSv2 + 2 sauts : le conteneur peut obtenir les identifiants du role IAM
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  user_data = templatefile("${path.module}/UserdataScript-docker.sh", {
    region    = var.aws_region
    registry  = split("/", aws_ecr_repository.app.repository_url)[0]
    image_url = "${aws_ecr_repository.app.repository_url}:${var.image_tag}"
  })
  user_data_replace_on_change = true

  depends_on = [aws_secretsmanager_secret_version.db]

  # Phase 7 : "most_recent" change d'AMI a chaque nouvelle image Ubuntu publiee, ce qui remplacerait
  # l'instance a chaque plan (et bloquerait l'apply automatique du pipeline Terraform, garde-fou).
  # On garde l'AMI de la creation ; pour passer a la nouvelle : terraform apply -replace=aws_instance.docker_server
  lifecycle {
    ignore_changes = [ami]
  }

  tags = {
    Name = "university-docker-server"
  }
}
