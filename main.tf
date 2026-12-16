provider "aws" {
  region = var.aws_region
}

# Recherche de l'AMI Ubuntu 22.04 LTS (Jammy Jellyfish)
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# 1. Reseau virtuel (VPC)
resource "aws_vpc" "poc_vpc" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name = "university-poc-vpc"
  }
}

# 2. Internet Gateway
resource "aws_internet_gateway" "poc_igw" {
  vpc_id = aws_vpc.poc_vpc.id

  tags = {
    Name = "university-poc-igw"
  }
}

# 3. Sous-reseau public
resource "aws_subnet" "public_subnet" {
  vpc_id                  = aws_vpc.poc_vpc.id
  cidr_block              = var.public_subnet_cidr
  availability_zone       = "${var.aws_region}a"
  map_public_ip_on_launch = true

  tags = {
    Name = "university-poc-public-subnet"
  }
}

# 4. Table de routage publique
resource "aws_route_table" "public_rt" {
  vpc_id = aws_vpc.poc_vpc.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.poc_igw.id
  }

  tags = {
    Name = "university-poc-public-rt"
  }
}

resource "aws_route_table_association" "public_assoc" {
  subnet_id      = aws_subnet.public_subnet.id
  route_table_id = aws_route_table.public_rt.id
}

# 5. Security Group (HTTP port 80 et SSH port 22)
resource "aws_security_group" "web_poc_sg" {
  name        = "university-poc-web-sg"
  description = "Autorise HTTP (80) et SSH (22) pour le POC"
  vpc_id      = aws_vpc.poc_vpc.id

  ingress {
    description = "Acces HTTP application web"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "Acces SSH administration"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "university-poc-web-sg"
  }
}

# 6. Instance EC2 Ubuntu 22.04 avec execution automatique du script
resource "aws_instance" "web_poc" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = var.key_name
  subnet_id              = aws_subnet.public_subnet.id
  vpc_security_group_ids = [aws_security_group.web_poc_sg.id]

  user_data                   = file("${path.module}/UserdataScript-phase-2.sh")
  user_data_replace_on_change = true

  tags = {
    Name = "university-poc-web-server"
  }
}