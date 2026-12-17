provider "aws" {
  region = var.aws_region
}

locals {
  public_azs = ["${var.aws_region}a", "${var.aws_region}b"]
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

# 3. 2 sous-reseaux publics dans 2 AZ distinctes (requis pour ALB et ASG)
resource "aws_subnet" "public_subnet" {
  count                   = 2
  vpc_id                  = aws_vpc.poc_vpc.id
  cidr_block              = var.public_subnet_cidrs[count.index]
  availability_zone       = local.public_azs[count.index]
  map_public_ip_on_launch = true

  tags = {
    Name = "university-public-subnet-${count.index + 1}"
  }
}

# 4. Table de routage publique et associations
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
  count          = 2
  subnet_id      = aws_subnet.public_subnet[count.index].id
  route_table_id = aws_route_table.public_rt.id
}

# Passage de 1 a 2 subnets publics (phase 3) : le subnet existant devient l'element [0].
# Sans ces blocs "moved", Terraform detruirait et recreerait le subnet existant
# (et donc les EC2 qui sont dedans). Sans effet sur une infra creee de zero.
moved {
  from = aws_subnet.public_subnet
  to   = aws_subnet.public_subnet[0]
}

moved {
  from = aws_route_table_association.public_assoc
  to   = aws_route_table_association.public_assoc[0]
}