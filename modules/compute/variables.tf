variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "aws_region" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "public_subnet_ids" {
  type = list(string)
}

variable "app_subnet_ids" {
  type = list(string)
}

variable "alb_security_group_id" {
  type = string
}

variable "app_security_group_id" {
  type = string
}

variable "instance_profile_name" {
  type = string
}

variable "instance_type" {
  type    = string
  default = "t3.micro"
}

variable "ami_id" {
  description = "Override the AMI. Empty means the latest Amazon Linux 2023."
  type        = string
  default     = ""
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
  type    = number
  default = 60
}

variable "health_check_path" {
  type    = string
  default = "/health"
}

variable "db_host" {
  type    = string
  default = ""
}

variable "db_port" {
  type    = number
  default = 3306
}

variable "db_name" {
  type    = string
  default = "techstore"
}

variable "db_user" {
  type    = string
  default = ""
}

variable "db_password" {
  type      = string
  default   = ""
  sensitive = true
}

variable "health_check_grace_period" {
  description = "Seconds the ASG waits before it starts counting failed health checks. Docker install plus image build needs more than nginx did."
  type        = number
  default     = 420
}

variable "alb_deletion_protection" {
  description = "Block deletion of the load balancer. Off by default so terraform destroy works on a learning project."
  type        = bool
  default     = false
}
