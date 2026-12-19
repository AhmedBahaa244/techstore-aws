output "website_url" {
  description = "Open this in a browser. Plain HTTP for now."
  value       = "http://${module.compute.alb_dns_name}"
}

output "alb_dns_name" {
  value = module.compute.alb_dns_name
}

output "vpc_id" {
  value = module.network.vpc_id
}

output "public_subnet_ids" {
  value = module.network.public_subnet_ids
}

output "app_subnet_ids" {
  value = module.network.app_subnet_ids
}

output "db_subnet_ids" {
  value = module.network.db_subnet_ids
}

output "autoscaling_group_name" {
  value = module.compute.asg_name
}

output "db_address" {
  description = "RDS endpoint hostname. Only resolvable and reachable from inside the VPC."
  value       = module.database.address
}

output "db_port" {
  value = module.database.port
}

output "db_name" {
  value = module.database.db_name
}

output "db_username" {
  value = module.database.username
}

output "db_password" {
  description = "Generated database password. Also stored in the state file."
  value       = random_password.db.result
  sensitive   = true
}

output "cloudwatch_dashboard" {
  description = "Dashboard URL. Needs console access to open."
  value       = "https://${var.aws_region}.console.aws.amazon.com/cloudwatch/home?region=${var.aws_region}#dashboards:name=${module.monitoring.dashboard_name}"
}

output "account_id" {
  value = data.aws_caller_identity.current.account_id
}
