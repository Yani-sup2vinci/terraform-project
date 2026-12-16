terraform {
  # Desactive pour l'instant : state local sur mon Mac (phase 2)
   cloud {
     organization = "devops-casa"
  
     workspaces {
       project = "Projet Terraform"
       name    = "iac-project"
    }
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.92"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  required_version = ">= 1.2.0"
}