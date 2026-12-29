resource "aws_lb_target_group" "endpoint" {
  name        = "webhook-test-endpoint"
  target_type = "lambda"
}

resource "aws_lambda_permission" "from_alb" {
  statement_id  = "AllowExecutionFromALB"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.endpoint.function_name
  principal     = "elasticloadbalancing.amazonaws.com"
  source_arn    = aws_lb_target_group.endpoint.arn
}

resource "aws_lb_target_group_attachment" "endpoint" {
  target_group_arn = aws_lb_target_group.endpoint.arn
  target_id        = aws_lambda_function.endpoint.arn

  depends_on = [aws_lambda_permission.from_alb]
}

# Only requests whose path starts with the token reach the Lambda. Others get
# the listener's default response
resource "aws_lb_listener_rule" "endpoint" {
  listener_arn = var.alb_listener_arn
  priority     = var.listener_rule_priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.endpoint.arn
  }

  condition {
    host_header {
      values = [var.domain_name]
    }
  }

  condition {
    path_pattern {
      values = ["/${random_password.token.result}/*"]
    }
  }
}
