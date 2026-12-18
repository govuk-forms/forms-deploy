##
# A public endpoint for testing webhooks sent from forms-runner.
#
# Requests to /success get a 200 response and requests to /failure get a 400
# response. Anything else gets a 404. Each request is logged to CloudWatch.
##

resource "aws_lambda_function" "webhook_test_receiver" {
  #checkov:skip=CKV_AWS_272:we're not doing code signing on this lambda at the moment
  #checkov:skip=CKV_AWS_116:no dead letter queue needed, it is invoked synchronously
  #checkov:skip=CKV_AWS_117:lambda does not need access to things inside the VPC
  #checkov:skip=CKV_AWS_50 :not using X-Ray

  function_name = "${var.environment_name}-webhook-test-receiver"
  description   = "Receives webhooks for testing and responds with success or failure depending on the path"
  role          = aws_iam_role.webhook_test_receiver.arn

  runtime                        = "ruby3.4"
  handler                        = "handler.handle"
  reserved_concurrent_executions = 10
  timeout                        = 5

  filename         = data.archive_file.webhook_test_receiver.output_path
  source_code_hash = data.archive_file.webhook_test_receiver.output_base64sha256

  depends_on = [aws_cloudwatch_log_group.webhook_test_receiver]
}

resource "aws_lambda_function_url" "webhook_test_receiver" {
  #checkov:skip=CKV_AWS_258:webhooks are sent unauthenticated, so the URL must be public
  function_name      = aws_lambda_function.webhook_test_receiver.function_name
  authorization_type = "NONE"
}

# Public function URLs need permission for both lambda:InvokeFunctionUrl and
# lambda:InvokeFunction
resource "aws_lambda_permission" "webhook_test_receiver_invoke_url" {
  #checkov:skip=CKV_AWS_301:webhooks are sent unauthenticated, so the function URL must be public
  statement_id           = "AllowPublicFunctionUrlInvoke"
  action                 = "lambda:InvokeFunctionUrl"
  function_name          = aws_lambda_function.webhook_test_receiver.function_name
  principal              = "*"
  function_url_auth_type = "NONE"
}

resource "aws_lambda_permission" "webhook_test_receiver_invoke_function" {
  #checkov:skip=CKV_AWS_301:only allows invocation through the public function URL
  statement_id             = "AllowPublicInvokeViaFunctionUrl"
  action                   = "lambda:InvokeFunction"
  function_name            = aws_lambda_function.webhook_test_receiver.function_name
  principal                = "*"
  invoked_via_function_url = true
}

resource "aws_cloudwatch_log_group" "webhook_test_receiver" {
  #checkov:skip=CKV_AWS_338:We're happy with 30 days retention for now
  #checkov:skip=CKV_AWS_158:Amazon managed SSE is sufficient.
  name              = "/aws/lambda/${var.environment_name}-webhook-test-receiver"
  retention_in_days = 30
}

data "archive_file" "webhook_test_receiver" {
  type        = "zip"
  source_dir  = "${path.module}/webhook-test-receiver"
  output_path = "${path.module}/zip-files/webhook-test-receiver.zip"
}

resource "aws_iam_role" "webhook_test_receiver" {
  name = "${var.environment_name}-webhook-test-receiver"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Sid    = "AllowLambdaToAssume"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "webhook_test_receiver_basic_execution" {
  role       = aws_iam_role.webhook_test_receiver.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}
