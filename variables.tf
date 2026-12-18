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

variable "public_subnet_cidrs" {
  description = "Plages CIDR des 2 sous-reseaux publics"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.4.0/24"]
}

variable "private_subnet_cidrs" {
  description = "Plages CIDR des 2 sous-reseaux prives (RDS)"
  type        = list(string)
  default     = ["10.0.2.0/24", "10.0.3.0/24"]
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

variable "asg_min_size" {
  description = "Nombre minimum d'instances dans l'Auto Scaling Group"
  type        = number
  default     = 2
}

variable "asg_max_size" {
  description = "Nombre maximum d'instances dans l'Auto Scaling Group"
  type        = number
  default     = 4
}

variable "asg_desired_capacity" {
  description = "Nombre souhaite d'instances au demarrage"
  type        = number
  default     = 2
}

variable "alert_email" {
  description = "Adresse e-mail qui recoit les alertes CloudWatch (vide = pas d'abonnement)"
  type        = string
  default     = ""
}
