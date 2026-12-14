terraform {
  required_version = ">= 1.4"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region  = "us-west-2"
  profile = "terraform-local"
}

resource "aws_vpc" "photoshare" {
  cidr_block           = "10.20.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "photoshare-vpc"
  }
}

resource "aws_subnet" "public_a" {
  vpc_id            = aws_vpc.photoshare.id
  cidr_block        = "10.20.1.0/24"
  availability_zone = "us-west-2a"

  tags = {
    Name = "photoshare-public-a"
  }
}

resource "aws_subnet" "public_b" {
  vpc_id            = aws_vpc.photoshare.id
  cidr_block        = "10.20.2.0/24"
  availability_zone = "us-west-2b"

  tags = {
    Name = "photoshare-public-b"
  }
}

resource "aws_subnet" "private_a" {
  vpc_id            = aws_vpc.photoshare.id
  cidr_block        = "10.20.3.0/24"
  availability_zone = "us-west-2a"

  tags = {
    Name = "photoshare-private-a"
  }
}

resource "aws_subnet" "private_b" {
  vpc_id            = aws_vpc.photoshare.id
  cidr_block        = "10.20.4.0/24"
  availability_zone = "us-west-2b"

  tags = {
    Name = "photoshare-private-b"
  }
}

output "vpc_id" {
  value = aws_vpc.photoshare.id
}
resource "aws_internet_gateway" "photoshare" {
  vpc_id = aws_vpc.photoshare.id

  tags = {
    Name = "photoshare-igw"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.photoshare.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.photoshare.id
  }

  tags = {
    Name = "photoshare-public-rt"
  }
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.photoshare.id

  tags = {
    Name = "photoshare-private-rt"
  }
}

resource "aws_route_table_association" "public_a" {
  subnet_id      = aws_subnet.public_a.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "public_b" {
  subnet_id      = aws_subnet.public_b.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "private_a" {
  subnet_id      = aws_subnet.private_a.id
  route_table_id = aws_route_table.private.id
}

resource "aws_route_table_association" "private_b" {
  subnet_id      = aws_subnet.private_b.id
  route_table_id = aws_route_table.private.id
}
resource "aws_security_group" "alb" {
  name        = "photoshare-alb-sg"
  description = "Allow public HTTP traffic"
  vpc_id      = aws_vpc.photoshare.id

  ingress {
    from_port   = 80
    to_port     = 80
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
    Name = "photoshare-alb-sg"
  }
}

resource "aws_security_group" "web" {
  name        = "photoshare-web-sg"
  description = "Allow traffic from load balancer"
  vpc_id      = aws_vpc.photoshare.id

  ingress {
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "photoshare-web-sg"
  }
}

resource "aws_security_group" "database" {
  name        = "photoshare-database-sg"
  description = "Allow PostgreSQL from web servers"
  vpc_id      = aws_vpc.photoshare.id

  ingress {
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.web.id]
  }

  tags = {
    Name = "photoshare-database-sg"
  }
}
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

resource "aws_lb" "photoshare" {
  name               = "photoshare-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]

  subnets = [
    aws_subnet.public_a.id,
    aws_subnet.public_b.id
  ]

  tags = {
    Name = "photoshare-alb"
  }
}

resource "aws_lb_target_group" "web" {
  name        = "photoshare-web-tg"
  port        = 80
  protocol    = "HTTP"
  vpc_id      = aws_vpc.photoshare.id
  target_type = "instance"

  health_check {
    path                = "/"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 30
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.photoshare.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}

output "website_url" {
  value = "http://${aws_lb.photoshare.dns_name}"
}