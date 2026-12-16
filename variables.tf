variable "aws_region" {
  description = "Region AWS de deploiement"
  type        = string
  default     = "us-east-1"
}

variable "vpc_cidr" {
  description = "Plage CIDR du VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  description = "Plage CIDR du sous-reseau public"
  type        = string
  default     = "10.0.1.0/24"
}

variable "instance_type" {
  description = "Type d'instance EC2"
  type        = string
  default     = "t2.micro"
}

variable "key_name" {
  description = "Nom de la paire de cles SSH AWS"
  type        = string
  default     = "vockey"
}


variable "private_subnet_cidrs" {
  description = "Plages CIDR des 2 sous-reseaux prives (RDS)"
  type        = list(string)
  default     = ["10.0.2.0/24", "10.0.3.0/24"]
}

variable "db_instance_class" {
  description = "Type d'instance RDS"
  type        = string
  default     = "db.t3.micro"
}

variable "db_username" {
  description = "Utilisateur principal de la base RDS"
  type        = string
  default     = "nodeapp"
}

variable "db_name" {
  description = "Nom de la base de donnees"
  type        = string
  default     = "STUDENTS"
}

variable "lab_instance_profile" {
  description = "Instance profile IAM fourni par AWS Academy"
  type        = string
  default     = "LabInstanceProfile"
}

variable "admin_cidr" {
  description = "Plage autorisee en SSH sur le serveur app"
  type        = string
  default     = "0.0.0.0/0"
}

variable "image_tag" {
  description = "Tag de l'image Docker a deployer"
  type        = string
  default     = "latest"
}
