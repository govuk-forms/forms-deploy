output "cribl_sqs_queue_arn" {
  description = "ARN of the SQS queue for Cribl S3 event notifications"
  value       = module.log_to_splunk.cribl_sqs_queue_arn
}

output "webhook_test_endpoint_url_parameter_name" {
  description = "Name of the SSM parameter holding the webhook test endpoint URL, including its secret token"
  value       = module.webhook_test_endpoint.url_parameter_name
}
