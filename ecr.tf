# Depot d'images Docker (Amazon ECR)
resource "aws_ecr_repository" "app" {
  name                 = "university-students-app"
  image_tag_mutability = "MUTABLE"
  force_delete         = true # permet le destroy meme s'il y a des images

  image_scanning_configuration {
    scan_on_push = true # analyse de securite a chaque push
  }

  tags = {
    Name = "university-students-app"
  }
}
# Phase 5 : chaque execution du pipeline pousse une nouvelle image.
# On ne garde que les 10 plus recentes pour limiter le cout de stockage
# ("latest" pointe toujours sur la plus recente, elle n'est donc jamais supprimee).
resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Garder les 10 images les plus recentes"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = { type = "expire" }
    }]
  })
}
