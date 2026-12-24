locals {
  function_name = "webhook-test-endpoint"
}

resource "random_password" "token" {
  length  = 32
  special = false
}

resource "aws_ssm_parameter" "url" {
  #checkov:skip=CKV_AWS_337:AWS managed key is sufficient for this parameter
  #checkov:skip=CKV2_FORMS_AWS_7:Terraform generates the token, so the value should update when it is replaced
  name        = "/tools/webhook-test-endpoint/url"
  description = "URL of the webhook test endpoint, including its secret token"
  type        = "SecureString"
  value       = "https://${var.domain_name}/${random_password.token.result}/"
}
