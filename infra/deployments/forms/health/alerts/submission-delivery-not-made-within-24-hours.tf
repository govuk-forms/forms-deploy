locals {
  oldest_undelivered_delivery_age_selector = "{\"form.submission.delivery.oldest_undelivered.age\", \"form.submission.mode\"=\"form\"}"
}

resource "aws_cloudwatch_metric_alarm" "submission_delivery_not_made_within_24_hours" {
  #checkov:skip=CKV_AWS_319:Actions are disabled until the runbook is written
  alarm_name        = "${var.environment}-submission-delivery-not-made-within-24-hours"
  alarm_description = <<EOF
A live submission in the ${var.environment} environment has an immediate delivery that has not been delivered more
than 24 hours after the submission was made, or the metric that measures this has not been reported for 30 minutes.

Follow the runbook to respond to this: https://github.com/govuk-forms/forms-team/wiki/Runbooks#handle-submission-deliveries-not-made-within-24-hours

Only close this Zendesk ticket when we get another Zendesk ticket to tell us that the alarm is in the OK state.
EOF

  evaluation_criteria {
    promql_criteria {
      query           = <<EOF
max(max_over_time(${local.oldest_undelivered_delivery_age_selector}[10m])) > 86400
or
absent_over_time(${local.oldest_undelivered_delivery_age_selector}[30m])
EOF
      pending_period  = 300
      recovery_period = 300
    }
  }

  evaluation_interval = 60

  alarm_actions   = [local.alert_severity.eu_west_2.info]
  ok_actions      = [local.alert_severity.eu_west_2.info]
  actions_enabled = false
}
