locals {
  submissions_without_immediate_delivery_selector = "{\"form.submission.without_immediate_delivery.count\", \"form.submission.mode\"=\"form\"}"
}

resource "aws_cloudwatch_metric_alarm" "submissions_without_immediate_delivery" {
  #checkov:skip=CKV_AWS_319:Actions are disabled until the runbook is written
  alarm_name        = "${var.environment}-submissions-without-immediate-delivery"
  alarm_description = <<EOF
There are one or more live submissions with no immediate delivery in the ${var.environment} environment, or the metric
that counts them has not been reported for 30 minutes.

Follow the runbook to respond to this: https://github.com/govuk-forms/forms-team/wiki/Runbooks#handle-live-submissions-without-an-immediate-delivery

Only close this Zendesk ticket when we get another Zendesk ticket to tell us that the alarm is in the OK state.
EOF

  evaluation_criteria {
    promql_criteria {
      query           = <<EOF
max(max_over_time(${local.submissions_without_immediate_delivery_selector}[10m])) > 0
or
absent_over_time(${local.submissions_without_immediate_delivery_selector}[30m])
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
