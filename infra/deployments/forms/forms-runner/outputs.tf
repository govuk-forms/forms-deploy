output "task_definition_name" {
  value = module.forms_runner.task_definition_name
}

output "target_group_arn" {
  value = module.forms_runner.target_group_arn
}

output "webhook_test_receiver_url" {
  description = "URL of the Lambda function for testing webhooks"
  value       = aws_lambda_function_url.webhook_test_receiver.function_url
}
