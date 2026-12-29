# Testing should only send a handful of requests an hour, so much more than
# that means someone else probably has the token
resource "aws_cloudwatch_metric_alarm" "invocations" {
  alarm_name          = "webhook-test-endpoint-high-invocations"
  alarm_description   = <<EOF
The webhook test endpoint received more than 500 requests in an hour. This is
much more than testing should send, so the URL's secret token may have leaked.

NEXT STEPS:

1. Log into the deploy account

2. Check the source IPs of recent requests in the ${aws_cloudwatch_log_group.endpoint.name} log group

3. If the requests are not from us, change the token by running this in infra/deployments/deploy/tools:
   terraform apply -replace=module.webhook_test_endpoint.random_password.token

4. Update the webhook URL on any test forms that use the endpoint
EOF
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "Invocations"
  namespace           = "AWS/Lambda"
  period              = 3600 # 1 hour
  statistic           = "Sum"
  threshold           = 500
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = aws_lambda_function.endpoint.function_name
  }

  alarm_actions = [var.alarm_topic_arn]
}
