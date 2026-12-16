# Nouveau serveur web : l'app seule, sans base de donnees
resource "aws_instance" "app_server" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = var.key_name
  subnet_id              = aws_subnet.public_subnet.id
  vpc_security_group_ids = [aws_security_group.app_sg.id]
  iam_instance_profile   = var.lab_instance_profile

  user_data                   = file("${path.module}/UserdataScript-phase-3.sh")
  user_data_replace_on_change = true

  # Le secret doit exister AVANT le demarrage de l'app
  depends_on = [aws_secretsmanager_secret_version.db]

  tags = {
    Name = "university-app-server"
  }
}