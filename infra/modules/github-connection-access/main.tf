locals {
  # Connections created before 1 July 2024 have `codestar-connections` in their
  # ARN, newer ones have `codeconnections`. A policy's resource prefix has to
  # match the resource's, so allow both forms of the same connection.
  # https://docs.aws.amazon.com/dtconsole/latest/userguide/security-iam.html
  connection_arns = [
    replace(var.connection_arn, ":codestar-connections:", ":codeconnections:"),
    replace(var.connection_arn, ":codeconnections:", ":codestar-connections:"),
  ]
}

# Each action prefix has its own condition keys, so each gets its own statement.
data "aws_iam_policy_document" "this" {
  statement {
    sid       = "UseConnectionToFetchRepos"
    actions   = ["codeconnections:UseConnection"]
    resources = local.connection_arns

    condition {
      test     = "StringEquals"
      variable = "codeconnections:FullRepositoryId"
      values   = var.repositories
    }

    condition {
      test     = "StringEquals"
      variable = "codeconnections:ProviderPermissionsRequired"
      values   = ["read_only"]
    }
  }

  # Keep this. CodeBuild's clone is checked against the codestar-connections:
  # name, not the codeconnections: one.
  statement {
    sid       = "UseConnectionToFetchReposLegacy"
    actions   = ["codestar-connections:UseConnection"]
    resources = local.connection_arns

    condition {
      test     = "StringEquals"
      variable = "codestar-connections:FullRepositoryId"
      values   = var.repositories
    }

    condition {
      test     = "StringEquals"
      variable = "codestar-connections:ProviderPermissionsRequired"
      values   = ["read_only"]
    }
  }

  statement {
    sid = "DescribeConnection"
    actions = [
      "codeconnections:GetConnection",
      "codeconnections:ListConnections",
      "codestar-connections:GetConnection",
      "codestar-connections:ListConnections",
    ]
    resources = local.connection_arns
  }
}

output "policy_json" {
  description = "An IAM policy document to merge into the role's policy with source_policy_documents"
  value       = data.aws_iam_policy_document.this.json
}
