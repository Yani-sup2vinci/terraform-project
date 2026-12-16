# Secret lu par l'application (le nom "Mydbsecret" est impose par le code de l'app)
resource "aws_secretsmanager_secret" "db" {
  name                    = "Mydbsecret"
  description             = "Identifiants RDS pour l application web"
  recovery_window_in_days = 0
}

# Contenu du secret : les 4 cles que l'app attend
resource "aws_secretsmanager_secret_version" "db" {
  secret_id = aws_secretsmanager_secret.db.id
  secret_string = jsonencode({
    user     = var.db_username
    password = random_password.db.result
    host     = aws_db_instance.students.address
    db       = var.db_name
  })
}