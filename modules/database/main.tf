terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

# RDS MySQL in the database subnets. No public access, no route to the
# internet, and the security group only accepts 3306 from the app instances.

resource "aws_db_subnet_group" "this" {
  name       = "${var.project_name}-${var.environment}-db"
  subnet_ids = var.db_subnet_ids

  tags = {
    Name = "${var.project_name}-${var.environment}-db-subnets"
  }
}

resource "aws_db_parameter_group" "this" {
  name        = "${var.project_name}-${var.environment}-mysql8"
  family      = "mysql8.0"
  description = "TechStore MySQL 8.0 parameters"

  parameter {
    name  = "slow_query_log"
    value = "1"
  }

  parameter {
    name  = "long_query_time"
    value = "2"
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-mysql8"
  }
}

resource "aws_db_instance" "this" {
  #checkov:skip=CKV_AWS_157:Multi-AZ is a variable (db_multi_az), default off because it roughly doubles the cost of a project paid for out of a student budget.
  #checkov:skip=CKV_AWS_161:IAM database authentication would need the instances to have an IAM role, which a Learner Lab cannot create; the app uses a password from RDS.
  #checkov:skip=CKV_AWS_293:Deletion protection is a variable (db_deletion_protection), default off so terraform destroy works.
  #checkov:skip=CKV2_AWS_69:The app connects without TLS. Turning on require_secure_transport would break it until the client is configured for TLS, which is a bigger change than this project needs.
  identifier = "${var.project_name}-${var.environment}-mysql"

  engine         = "mysql"
  engine_version = "8.0"
  instance_class = var.instance_class

  allocated_storage     = 20
  max_allocated_storage = 100
  storage_type          = "gp3"
  storage_encrypted     = true

  db_name  = var.db_name
  username = var.db_username
  password = var.db_password
  port     = 3306

  multi_az                = var.multi_az
  db_subnet_group_name    = aws_db_subnet_group.this.name
  vpc_security_group_ids  = [var.db_security_group_id]
  parameter_group_name    = aws_db_parameter_group.this.name
  publicly_accessible     = false
  backup_retention_period = var.backup_retention_period
  copy_tags_to_snapshot   = true

  enabled_cloudwatch_logs_exports = ["error", "slowquery"]

  auto_minor_version_upgrade = true
  apply_immediately          = true

  # A learning project has to be destroyable in one command. A final snapshot
  # would keep costing money and block the destroy.
  skip_final_snapshot = true
  deletion_protection = var.deletion_protection

  performance_insights_enabled = false

  # Enhanced monitoring needs a role for the RDS agent, so it follows the same
  # switch as the instance role.
  monitoring_interval = var.enable_enhanced_monitoring ? 60 : 0
  monitoring_role_arn = var.enable_enhanced_monitoring ? aws_iam_role.rds_monitoring[0].arn : null

  tags = {
    Name = "${var.project_name}-${var.environment}-mysql"
  }
}

resource "aws_iam_role" "rds_monitoring" {
  count = var.enable_enhanced_monitoring ? 1 : 0

  name = "${var.project_name}-${var.environment}-rds-monitoring"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "monitoring.rds.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "rds_monitoring" {
  count = var.enable_enhanced_monitoring ? 1 : 0

  role       = aws_iam_role.rds_monitoring[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonRDSEnhancedMonitoringRole"
}
