data "aws_caller_identity" "current" {}

module "github_connection_access" {
  source         = "../github-connection-access"
  connection_arn = var.codestar_connection_arn
  repositories   = [module.github_repositories.e2e_tests]
}

data "aws_iam_policy_document" "main_permissions" {
  source_policy_documents = [module.github_connection_access.policy_json]

  statement {
    actions = [
      "logs:PutLogEvents",
      "logs:CreateLogStream",
      "logs:CreateLogGroup"
    ]
    resources = ["arn:aws:logs:eu-west-2:${data.aws_caller_identity.current.account_id}:log-group:/aws/codebuild/*"]
    effect    = "Allow"
  }
  statement {
    actions = ["codebuild:*"]
    resources = [
      module.docker_build.arn
    ]
    effect = "Allow"
  }

  statement {
    actions = [
      "s3:PutObject",
      "s3:GetObject",
      "s3:DeleteObject",
      "s3:ListBucket"
    ]
    resources = ["${module.artifact_bucket.arn}/*"]
    effect    = "Allow"
  }
}

resource "aws_iam_policy" "main_permissions" {
  name        = "codepipline-e2e-image"
  description = "Used by codepipeline to build the e2e images"
  path        = "/"
  policy      = data.aws_iam_policy_document.main_permissions.json
}

data "aws_iam_policy_document" "codepipeline_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type = "Service"
      identifiers = [
        "codepipeline.amazonaws.com",
      ]
    }
  }
}

resource "aws_iam_role" "this" {
  name        = "codepipeline-e2e-image"
  description = "Used by codepipeline to build the e2e images"

  assume_role_policy = data.aws_iam_policy_document.codepipeline_assume_role.json
}

resource "aws_iam_role_policy_attachment" "this" {
  policy_arn = aws_iam_policy.main_permissions.arn
  role       = aws_iam_role.this.id
}
