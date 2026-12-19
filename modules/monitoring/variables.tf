variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "aws_region" {
  type = string
}

variable "alb_arn_suffix" {
  type = string
}

variable "target_group_arn_suffix" {
  description = "ARN suffix of the target group."
  type        = string
}

variable "asg_name" {
  type = string
}

variable "db_identifier" {
  type = string
}

variable "alarm_email" {
  type    = string
  default = ""
}
