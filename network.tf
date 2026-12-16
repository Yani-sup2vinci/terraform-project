locals {
  db_azs = ["${var.aws_region}a", "${var.aws_region}b"]
}

# 2 sous-reseaux prives : RDS exige 2 zones (AZ) differentes
resource "aws_subnet" "private_db" {
  count                   = 2
  vpc_id                  = aws_vpc.poc_vpc.id
  cidr_block              = var.private_subnet_cidrs[count.index]
  availability_zone       = local.db_azs[count.index]
  map_public_ip_on_launch = false

  tags = {
    Name = "university-private-db-${count.index + 1}"
  }
}

# Table de routage privee : AUCUNE route vers Internet
resource "aws_route_table" "private_rt" {
  vpc_id = aws_vpc.poc_vpc.id

  tags = {
    Name = "university-private-rt"
  }
}

resource "aws_route_table_association" "private_assoc" {
  count          = 2
  subnet_id      = aws_subnet.private_db[count.index].id
  route_table_id = aws_route_table.private_rt.id
}

# Groupe de sous-reseaux utilise par RDS
resource "aws_db_subnet_group" "db" {
  name       = "university-db-subnet-group"
  subnet_ids = aws_subnet.private_db[*].id

  tags = {
    Name = "university-db-subnet-group"
  }
}