locals {
  name = "${var.project_name}-${var.environment}"
}

data "aws_caller_identity" "current" {}

# A generated database password. It lives in the state file, so the state file
# is a secret. Read it with: terraform output -raw db_password
resource "random_password" "db" {
  length  = 24
  special = false # keeps the string safe inside connection strings and the RDS console
}

module "network" {
  source = "./modules/network"

  project_name       = var.project_name
  environment        = var.environment
  vpc_cidr           = var.vpc_cidr
  az_count           = var.az_count
  single_nat_gateway = var.single_nat_gateway
  enable_flow_logs   = var.enable_flow_logs
}

module "security" {
  source = "./modules/security"

  project_name = var.project_name
  environment  = var.environment
  vpc_id       = module.network.vpc_id
}

module "compute" {
  source = "./modules/compute"

  project_name            = var.project_name
  environment             = var.environment
  aws_region              = var.aws_region
  vpc_id                  = module.network.vpc_id
  public_subnet_ids       = module.network.public_subnet_ids
  app_subnet_ids          = module.network.app_subnet_ids
  alb_security_group_id   = module.security.alb_security_group_id
  app_security_group_id   = module.security.app_security_group_id
  instance_profile_name   = var.create_instance_role ? aws_iam_instance_profile.app[0].name : ""
  instance_type           = var.instance_type
  ami_id                  = var.instance_ami_id
  asg_min_size            = var.asg_min_size
  asg_desired_capacity    = var.asg_desired_capacity
  asg_max_size            = var.asg_max_size
  cpu_target_value        = var.cpu_target_value
  health_check_path       = var.health_check_path
  alb_deletion_protection = var.alb_deletion_protection

  # The instances only get told where the database is. Nothing in the page
  # writes to it yet; see the "not done yet" section of the README.
  db_host     = module.database.address
  db_port     = module.database.port
  db_name     = module.database.db_name
  db_user     = module.database.username
  db_password = random_password.db.result
}

module "database" {
  source = "./modules/database"

  project_name               = var.project_name
  environment                = var.environment
  db_subnet_ids              = module.network.db_subnet_ids
  db_security_group_id       = module.security.db_security_group_id
  instance_class             = var.db_instance_class
  db_name                    = var.db_name
  db_username                = var.db_username
  db_password                = random_password.db.result
  multi_az                   = var.db_multi_az
  backup_retention_period    = var.db_backup_retention_period
  deletion_protection        = var.db_deletion_protection
  enable_enhanced_monitoring = var.enable_enhanced_monitoring
}

module "monitoring" {
  source = "./modules/monitoring"

  project_name            = var.project_name
  environment             = var.environment
  aws_region              = var.aws_region
  alb_arn_suffix          = module.compute.alb_arn_suffix
  target_group_arn_suffix = module.compute.target_group_arn_suffix
  asg_name                = module.compute.asg_name
  db_identifier           = module.database.identifier
  alarm_email             = var.alarm_email
}
