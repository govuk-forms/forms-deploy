output "healthy_host_count_alarms" {
  value       = aws_cloudwatch_metric_alarm.healthy_host_alarms
  description = "The alarms configured to monitor the number of healthy hosts in each load balancer target group "
}

output "alert_severity" {
  value       = local.alert_severity
  description = "Alert severity is a collection of maps from severity level to the channel that should be used for that severity"
}
