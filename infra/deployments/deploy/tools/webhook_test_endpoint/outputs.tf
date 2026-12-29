output "url_parameter_name" {
  description = "Name of the SSM parameter holding the endpoint's URL, including its secret token"
  value       = aws_ssm_parameter.url.name
}
