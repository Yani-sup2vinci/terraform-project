# Pare-feu du serveur d'application
resource "aws_security_group" "app_sg" {
  name        = "university-app-sg"
  description = "HTTP public et SSH admin pour le serveur app"
  vpc_id      = aws_vpc.poc_vpc.id

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "SSH admin"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.admin_cidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "university-app-sg"
  }
}

# Pare-feu de la base : MySQL (3306) seulement depuis le serveur app
resource "aws_security_group" "db_sg" {
  name        = "university-db-sg"
  description = "MySQL accessible uniquement depuis le serveur app"
  vpc_id      = aws_vpc.poc_vpc.id

  ingress {
    description     = "MySQL depuis le serveur app"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.app_sg.id]
  }

  # TEMPORAIRE : pour la migration depuis l'EC2 phase 1 (a supprimer apres)
  ingress {
    description     = "MySQL depuis EC2 phase 1 pour migration"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.web_poc_sg.id]
  }

  tags = {
    Name = "university-db-sg"
  }
}
