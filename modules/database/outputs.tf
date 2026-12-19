output "address" {
  description = "Hostname only, without the port."
  value       = aws_db_instance.this.address
}

output "endpoint" {
  description = "Hostname:port, the form clients usually want."
  value       = aws_db_instance.this.endpoint
}

output "port" {
  value = aws_db_instance.this.port
}

output "db_name" {
  value = aws_db_instance.this.db_name
}

output "username" {
  value = aws_db_instance.this.username
}

output "identifier" {
  value = aws_db_instance.this.identifier
}

output "multi_az" {
  value = aws_db_instance.this.multi_az
}
