terraform {
  cloud {
    organization = "devops-casa"

    workspaces {
      project = "Projet Terraform"
      name = "iac-project"
    }
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.92"
    }
  }

  required_version = ">= 1.2.0"
}