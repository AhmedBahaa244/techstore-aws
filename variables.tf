variable "aws_region" {
  description = "Region everything is created in."
  type        = string
  default     = "eu-central-1"
}

variable "project_name" {
  description = "Prefix for every resource name."
  type        = string
  default     = "techstore"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,14}$", var.project_name))
    error_message = "Use 2-15 lowercase letters, digits or dashes. Some AWS names (ALB, target group) are limited to 32 characters."
  }
}

variable "environment" {
  description = "Environment name. Kept short because it goes into resource names."
  type        = string
  default     = "dev"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,9}$", var.environment))
    error_message = "Use 2-10 lowercase letters, digits or dashes."
  }
}

# ---------------------------------------------------------------- network ---

variable "vpc_cidr" {
  description = "VPC CIDR. Subnets are carved out of it with cidrsubnet()."
  type        = string
  default     = "10.0.0.0/16"
}

variable "az_count" {
  description = "How many Availability Zones to spread across. Two is the minimum for anything you call highly available."
  type        = number
  default     = 2

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 3
    error_message = "Use 2 or 3 AZs."
  }
}

variable "single_nat_gateway" {
  description = "true = one NAT gateway for every AZ (cheap, one failure domain). false = one NAT per AZ (survives an AZ failure, costs ~3x more)."
  type        = bool
  default     = true
}

# ---------------------------------------------------------------- compute ---

variable "instance_type" {
  description = "App server size. t3.micro is enough for nginx and a status page."
  type        = string
  default     = "t3.micro"
}

variable "asg_min_size" {
  type    = number
  default = 2
}

variable "asg_desired_capacity" {
  type    = number
  default = 2
}

variable "asg_max_size" {
  type    = number
  default = 4
}

variable "cpu_target_value" {
  description = "Average CPU the scaling policy tries to hold, in percent."
  type        = number
  default     = 60
}

variable "health_check_path" {
  description = "Path the target group polls. Served by nginx directly, so it does not depend on the app."
  type        = string
  default     = "/health"
}

variable "instance_ami_id" {
  description = "Optional AMI override. Empty means the latest Amazon Linux 2023 x86_64 AMI."
  type        = string
  default     = ""
}

# --------------------------------------------------------------- database ---

variable "db_instance_class" {
  type    = string
  default = "db.t3.micro"
}

variable "db_name" {
  type    = string
  default = "techstore"
}

variable "db_username" {
  type    = string
  default = "techstore_admin"
}

variable "db_multi_az" {
  description = "false = single AZ (cheap, fine for learning). true = standby in a second AZ (survives an AZ failure, roughly doubles the cost)."
  type        = bool
  default     = false
}

variable "db_backup_retention_period" {
  description = "Days of automated backups. 0 disables them (dev default, keeps the bill down)."
  type        = number
  default     = 1
}

variable "db_deletion_protection" {
  description = "Blocks terraform destroy of the database. Off by default so destroy works; turn it on for anything you care about."
  type        = bool
  default     = false
}

# ------------------------------------------------------------- monitoring ---

variable "alarm_email" {
  description = "Optional email for CloudWatch alarms. Empty means the alarms are created with no notification action, so you can still see them in the console."
  type        = string
  default     = ""
}

variable "create_instance_role" {
  description = "Create the IAM role and instance profile for the instances (SSM access). Set to false in an AWS Academy Learner Lab, where IAM creation is blocked; the instances then run without a profile and you cannot use SSM."
  type        = bool
  default     = true
}

variable "enable_flow_logs" {
  description = "Create VPC flow logs. Needs an IAM role, which an AWS Academy Learner Lab cannot create."
  type        = bool
  default     = true
}

variable "enable_enhanced_monitoring" {
  description = "Enable RDS enhanced monitoring. Needs an IAM role, which an AWS Academy Learner Lab cannot create."
  type        = bool
  default     = true
}

variable "alb_deletion_protection" {
  description = "Block deletion of the load balancer. Off by default so terraform destroy works on a learning project."
  type        = bool
  default     = false
}
