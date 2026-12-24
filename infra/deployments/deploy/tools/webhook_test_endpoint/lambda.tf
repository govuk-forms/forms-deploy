# Only the handler is packaged: the Gemfile and specs alongside it are for
# running the tests
data "archive_file" "handler" {
  type        = "zip"
  output_path = "${path.module}/zip-files/webhook-test-endpoint.zip"

  source {
    content  = file("${path.module}/lambda/handler.rb")
    filename = "handler.rb"
  }
}

resource "aws_lambda_function" "endpoint" {
  #checkov:skip=CKV_AWS_272:we're not doing code signing on this lambda at the moment
  #checkov:skip=CKV_AWS_116:no dead letter queue, the ALB invokes the function synchronously
  #checkov:skip=CKV_AWS_117:lambda does not need access to things inside the VPC
  #checkov:skip=CKV_AWS_50 :not using X-Ray
  #checkov:skip=CKV_AWS_173:the function has no environment variables

  function_name = local.function_name
  description   = "Logs test webhook requests and returns a status code chosen by the request path"
  role          = aws_iam_role.endpoint.arn

  runtime       = "ruby3.4"
  handler       = "handler.handler"
  architectures = ["arm64"]
  timeout       = 3
  memory_size   = 128

  # Limits the cost if someone with the token floods the endpoint. The ALB
  # returns 503 for requests over this limit
  reserved_concurrent_executions = 2

  filename         = data.archive_file.handler.output_path
  source_code_hash = data.archive_file.handler.output_base64sha256

  # Otherwise Lambda creates the log group itself on first invocation, without
  # a retention period, and creating it here then fails
  depends_on = [aws_cloudwatch_log_group.endpoint]
}

resource "aws_cloudwatch_log_group" "endpoint" {
  #checkov:skip=CKV_AWS_338:requests can contain submission data, so we only keep them for a week
  #checkov:skip=CKV_AWS_158:Amazon managed SSE is sufficient.
  name              = "/aws/lambda/${local.function_name}"
  retention_in_days = 7
}
