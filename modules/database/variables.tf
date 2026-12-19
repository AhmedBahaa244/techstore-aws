variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "db_subnet_ids" {
  type = list(string)
}

variable "db_security_group_id" {
  type = string
}

variable "instance_class" {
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

variable "db_password" {
  type      = string
  sensitive = true
}

variable "multi_az" {
  type    = bool
  default = false
}

variable "backup_retention_period" {
  type    = number
  default = 1
}

variable "deletion_protection" {
  type    = bool
  default = false
}

variable "enable_enhanced_monitoring" {
  description = "Enable RDS enhanced monitoring. Needs an IAM role, which an AWS Academy Learner Lab cannot create."
  type        = bool
  default     = true
}
