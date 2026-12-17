# Pare-feu de l'Application Load Balancer (point d'entree public HTTP)
resource "aws_security_group" "alb_sg" {
  name        = "university-alb-sg"
  description = "Autorise le trafic HTTP entrant sur le Load Balancer"
  vpc_id      = aws_vpc.poc_vpc.id

  ingress {
    description = "HTTP public"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "university-alb-sg"
  }
}

# Pare-feu des instances EC2 de l'Auto Scaling Group : HTTP uniquement depuis l'ALB, SSH admin.
# ATTENTION : la "description" d'un security group force sa RECREATION si on la modifie.
# On garde donc le texte deja deploye en phase 2, meme si les regles ont change depuis.
resource "aws_security_group" "app_sg" {
  name        = "university-app-sg"
  description = "HTTP public et SSH admin pour le serveur app"
  vpc_id      = aws_vpc.poc_vpc.id

  ingress {
    description     = "HTTP depuis ALB uniquement"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_sg.id]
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

# Pare-feu de la base RDS : MySQL (3306) uniquement depuis les instances de l'app.
# Description inchangee depuis la phase 2 (la modifier recreerait ce SG, attache a RDS).
resource "aws_security_group" "db_sg" {
  name        = "university-db-sg"
  description = "MySQL accessible uniquement depuis le serveur app"
  vpc_id      = aws_vpc.poc_vpc.id

  ingress {
    description     = "MySQL depuis les instances app"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.app_sg.id]
  }

  tags = {
    Name = "university-db-sg"
  }
}

# Pare-feu supplementaire de l'EC2 Docker (phase 4) : acces HTTP direct depuis Internet.
# L'EC2 Docker n'est pas derriere l'ALB : sans ce SG, app_sg (HTTP depuis l'ALB seulement)
# bloquerait docker_url. Elle garde aussi app_sg pour l'acces a RDS et le SSH.
resource "aws_security_group" "docker_sg" {
  name        = "university-docker-sg"
  description = "HTTP public pour tester l EC2 Docker de la phase 4"
  vpc_id      = aws_vpc.poc_vpc.id

  ingress {
    description = "HTTP public vers le conteneur"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "university-docker-sg"
  }
}
