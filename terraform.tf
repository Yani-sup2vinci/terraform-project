terraform {
  # State stocke dans HCP Terraform (mode Remote).
  # Regle d'equipe : un workspace = UN SEUL labo AWS. Ne jamais mettre dans
  # "iac-project" les identifiants d'un autre labo (les ressources se melangeraient).
  # Pour tester dans un autre labo : creer un autre workspace et changer "name".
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