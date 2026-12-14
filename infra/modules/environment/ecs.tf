resource "aws_ecs_cluster" "forms" {
  name = "forms-${var.env_name}"

  setting {
    name  = "containerInsights"
    value = "enhanced"
  }
}

# Services in this namespace can call each other by name through ECS Service Connect
resource "aws_service_discovery_http_namespace" "forms" {
  name        = "forms-${var.env_name}"
  description = "ECS Service Connect namespace for GOV.UK Forms"
}

# Tasks in this security group can call forms-admin through Service Connect.
# It's created here, rather than by either app, so that neither app's
# Terraform depends on the other's.
resource "aws_security_group" "forms_admin_service_connect_clients" {
  #checkov:skip=CKV2_AWS_5:Attached to the forms-runner ECS service
  name        = "forms-admin-service-connect-clients-${var.env_name}"
  description = "Tasks allowed to call forms-admin through Service Connect"
  vpc_id      = aws_vpc.forms.id
}


## ECS Events Role
## This is a common role used by EventBridge to run ECS tasks. Only needs to be created once per account.

data "aws_iam_policy_document" "ecs_events_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]
    effect  = "Allow"

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ecs_events" {
  name               = "ecs-events-role"
  assume_role_policy = data.aws_iam_policy_document.ecs_events_assume_role.json
}

resource "aws_iam_role_policy_attachment" "ecs_events_policy" {
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEC2ContainerServiceEventsRole"
  role       = aws_iam_role.ecs_events.name
}
