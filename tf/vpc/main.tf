terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}



variable "account_id" {
  description = "The only AWS account this code may touch (pass with -var)"
  type        = string
}

variable "ssh_from_cidr" {
  description = "Your IP as a /32, allowed to SSH in (pass with -var)"
  type        = string
}

provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [var.account_id]
  profile             = "personal-lab"

  default_tags {
    tags = {
      lab = "net"
    }
  }
}

resource "aws_vpc" "lab" {
  cidr_block           = "10.20.0.0/16"
  enable_dns_hostnames = true
}


resource "aws_subnet" "pub_a" {
  vpc_id            = aws_vpc.lab.id
  cidr_block        = "10.20.0.0/24"
  availability_zone = "us-east-1a"
}

resource "aws_subnet" "pub_b" {
  vpc_id            = aws_vpc.lab.id
  cidr_block        = "10.20.1.0/24"
  availability_zone = "us-east-1b"
}

resource "aws_subnet" "priv_a" {
  vpc_id            = aws_vpc.lab.id
  cidr_block        = "10.20.10.0/24"
  availability_zone = "us-east-1a"
}


resource "aws_subnet" "priv_b" {
  vpc_id            = aws_vpc.lab.id
  cidr_block        = "10.20.11.0/24"
  availability_zone = "us-east-1b"
}


resource "aws_internet_gateway" "lab" {
  vpc_id = aws_vpc.lab.id
}

resource "aws_route_table" "pub_rt" {
  vpc_id = aws_vpc.lab.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.lab.id
  }
}

resource "aws_route_table_association" "pub_a" {
  subnet_id      = aws_subnet.pub_a.id
  route_table_id = aws_route_table.pub_rt.id
}


resource "aws_route_table_association" "pub_b" {
  subnet_id      = aws_subnet.pub_b.id
  route_table_id = aws_route_table.pub_rt.id
}


resource "aws_security_group" "lab_sg" {
  name   = "lab-sg"
  vpc_id = aws_vpc.lab.id
  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.ssh_from_cidr]
  }


  ingress {
    description = "all from vpc"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [aws_vpc.lab.cidr_block]
  }

  egress {
    description = "all to internet"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}


resource "aws_network_interface" "web" {
  subnet_id       = aws_subnet.pub_a.id
  security_groups = [aws_security_group.lab_sg.id]
}

moved {
  from = aws_network_interface.lab
  to   = aws_network_interface.web
}

# NAT: plan only, it bills from the moment it exists


# resource "aws_eip" "nat" {
# domain = "vpc"

# }

# resource "aws_nat_gateway" "lab" {
#   allocation_id = aws_eip.nat.id
#   subnet_id     = aws_subnet.pub_a.id
# depends_on = [aws_internet_gateway.lab]
# }

# resource "aws_route_table" "priv_rt" {
#   vpc_id = aws_vpc.lab.id
#   route {
#     cidr_block = "0.0.0.0/0"
#     nat_gateway_id = aws_nat_gateway.lab.id
#   }
# }



# resource "aws_route_table_association" "priv_a" {
#   subnet_id      = aws_subnet.priv_a.id
#   route_table_id = aws_route_table.priv_rt.id
# }


# resource "aws_route_table_association" "priv_b" {
#   subnet_id      = aws_subnet.priv_b.id
#   route_table_id = aws_route_table.priv_rt.id
# }

