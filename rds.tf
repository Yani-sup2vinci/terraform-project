# Mot de passe genere automatiquement (jamais ecrit dans le code)
resource "random_password" "db" {
  length           = 16
  special          = true
  override_special = "!#$%^&*()-_=+"
}

# Base MySQL geree par AWS, dans les sous-reseaux prives

resource "aws_db_instance" "students" {
  identifier        = "university-students-db"
  engine            = "mysql"
  engine_version    = "8.0"
  instance_class    = var.db_instance_class
  allocated_storage = 20
  storage_type      = "gp2"
  storage_encrypted = true

  db_name  = var.db_name
  username = var.db_username
  password = random_password.db.result

  db_subnet_group_name   = aws_db_subnet_group.db.name
  vpc_security_group_ids = [aws_security_group.db_sg.id]
  publicly_accessible    = false
  multi_az               = false
  availability_zone      = "${var.aws_region}a"

  backup_retention_period = 0
  skip_final_snapshot     = true
  deletion_protection     = false
  apply_immediately       = true

  tags = {
    Name = "university-students-db"
  }
}