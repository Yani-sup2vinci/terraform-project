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