terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

# Security groups are chained, not opened by CIDR range:
#   internet -> alb (80) -> app (80) -> db (3306)
# The app group accepts traffic only from the ALB group, and the db group only
# from the app group. Nothing in the private tiers is reachable from outside.

resource "aws_security_group" "alb" {
  #checkov:skip=CKV2_AWS_5:Attached to the load balancer in the compute module; checkov cannot follow the reference across modules.
  name_prefix = "${var.project_name}-${var.environment}-alb-"
  description = "Public load balancer: HTTP from the internet"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.project_name}-${var.environment}-alb-sg"
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  #checkov:skip=CKV_AWS_260:This is the public load balancer. It has to accept HTTP from the internet; there is no HTTPS yet.
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from anywhere (no HTTPS yet, see README)"
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "alb_to_app" {
  security_group_id            = aws_security_group.alb.id
  description                  = "Forward requests to the app instances"
  referenced_security_group_id = aws_security_group.app.id
  from_port                    = 80
  to_port                      = 80
  ip_protocol                  = "tcp"
}

resource "aws_security_group" "app" {
  #checkov:skip=CKV2_AWS_5:Attached to the launch template in the compute module; checkov cannot follow the reference across modules.
  name_prefix = "${var.project_name}-${var.environment}-app-"
  description = "App instances: HTTP from the ALB only, no SSH"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.project_name}-${var.environment}-app-sg"
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  #checkov:skip=CKV_AWS_260:Source is the load balancer security group, not 0.0.0.0/0. The check reads the referenced group as open.
  security_group_id            = aws_security_group.app.id
  description                  = "HTTP from the load balancer"
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = 80
  to_port                      = 80
  ip_protocol                  = "tcp"
}

# Outbound is open because the instances need dnf, SSM and CloudWatch through
# the NAT gateway. Inbound is the part that matters here.
resource "aws_vpc_security_group_egress_rule" "app_all" {
  security_group_id = aws_security_group.app.id
  description       = "Outbound to NAT for package updates, SSM and CloudWatch"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_security_group" "db" {
  #checkov:skip=CKV2_AWS_5:Attached to the RDS instance in the database module; checkov cannot follow the reference across modules.
  name_prefix = "${var.project_name}-${var.environment}-db-"
  description = "RDS: MySQL from the app instances only"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.project_name}-${var.environment}-db-sg"
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "db_from_app" {
  security_group_id            = aws_security_group.db.id
  description                  = "MySQL from the app instances"
  referenced_security_group_id = aws_security_group.app.id
  from_port                    = 3306
  to_port                      = 3306
  ip_protocol                  = "tcp"
}

# No egress rules: RDS does not start connections.
