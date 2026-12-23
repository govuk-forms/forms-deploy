# forms-admin and forms-runner generate each webhook's signing secret as an HMAC with this key, so both apps generate
# the same secret without storing or sending it.
#
# Replacing or deleting this key would change every webhook's signing secret.
resource "aws_kms_key" "webhook_signing" {
  #checkov:skip=CKV_AWS_7:KMS doesn't support automatic rotation of HMAC keys, and rotating it would change every signing secret.
  description              = "Key used to generate webhook signing secrets in ${var.env_name}"
  key_usage                = "GENERATE_VERIFY_MAC"
  customer_master_key_spec = "HMAC_256"
  deletion_window_in_days  = 30
  policy                   = data.aws_iam_policy_document.webhook_signing_key.json

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "webhook_signing" {
  name          = "alias/webhook-signing-${var.env_name}"
  target_key_id = aws_kms_key.webhook_signing.key_id
}

data "aws_iam_policy_document" "webhook_signing_key" {
  #checkov:skip=CKV_AWS_111:AWS suggest the EnableIamAccess statement for key policies.
  #checkov:skip=CKV_AWS_109:AWS suggest the EnableIamAccess statement for key policies.
  #checkov:skip=CKV_AWS_356:Resource "*" is OK here because the only resource it can refer to is the key to which the policy is attached

  # Access to the key is granted by the IAM policies of the apps' task roles.
  # https://docs.aws.amazon.com/kms/latest/developerguide/key-policy-default.html#key-policy-default-allow-root-enable-iam
  statement {
    sid    = "EnableIamAccess"
    effect = "Allow"
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
    actions   = ["kms:*"]
    resources = ["*"]
  }
}
