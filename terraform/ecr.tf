# Private Amazon ECR repository to store immutable Wisecow container images
resource "aws_ecr_repository" "wisecow" {
  count                = var.create_ecr ? 1 : 0
  name                 = var.ecr_repository_name
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = {
    Name = var.ecr_repository_name
  }
}

# Automatically expire older images beyond the most recent 10 builds to control ECR storage
resource "aws_ecr_lifecycle_policy" "wisecow" {
  count      = var.create_ecr ? 1 : 0
  repository = aws_ecr_repository.wisecow[0].name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Keep last 10 tagged images"
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = 10
        }
        action = {
          type = "expire"
        }
      }
    ]
  })
}
