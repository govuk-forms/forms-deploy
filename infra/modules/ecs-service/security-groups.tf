data "aws_vpc_endpoint" "s3" {
  vpc_id       = var.vpc_id
  service_name = "com.amazonaws.eu-west-2.s3"
}

data "aws_prefix_list" "private_s3" {
  prefix_list_id = data.aws_vpc_endpoint.s3.prefix_list_id
}

resource "aws_security_group" "baseline" {
  #checkov:skip=CKV2_AWS_5:The security groups are attached in ecs.tf
  name        = "${var.application}-${var.env_name}"
  description = "Ingress from VPC, egress to VPC and S3"
  vpc_id      = var.vpc_id
}

resource "aws_security_group_rule" "ingress_from_vpc" {
  description       = "permit inbound form the VPC to the container port"
  type              = "ingress"
  from_port         = var.container_port
  to_port           = var.container_port
  protocol          = "tcp"
  cidr_blocks       = [var.vpc_cidr_block]
  security_group_id = aws_security_group.baseline.id
}

resource "aws_security_group_rule" "egress_to_s3_endpoint" {
  description       = "permit outbound to the AWS S3 ip addresses"
  type              = "egress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = flatten(data.aws_prefix_list.private_s3.cidr_blocks)
  security_group_id = aws_security_group.baseline.id
}

resource "aws_security_group_rule" "egress_to_vpc_https" {
  description       = "Permit outbound to VPC CIDR on 443"
  type              = "egress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = [var.vpc_cidr_block]
  security_group_id = aws_security_group.baseline.id
}
moved {
  from = aws_security_group_rule.egress_to_vpc
  to   = aws_security_group_rule.egress_to_vpc_https
}

resource "aws_security_group_rule" "egress_to_vpc_http" {
  count = var.internal_sub_domain != null ? 1 : 0

  description       = "Permit outbound to VPC CIDR on 80"
  type              = "egress"
  from_port         = 80
  to_port           = 80
  protocol          = "tcp"
  cidr_blocks       = [var.vpc_cidr_block]
  security_group_id = aws_security_group.baseline.id
}

resource "aws_security_group_rule" "egress_to_redis" {
  count = var.permit_redis_egress ? 1 : 0

  description       = "Permit outbound to the redis port 6379"
  type              = "egress"
  from_port         = 6379
  to_port           = 6379
  protocol          = "tcp"
  cidr_blocks       = [var.vpc_cidr_block]
  security_group_id = aws_security_group.baseline.id
}

resource "aws_security_group_rule" "egress_to_rds" {
  count = var.permit_postgres_egress ? 1 : 0

  description       = "Permit outbound to the postgres port 5432"
  type              = "egress"
  from_port         = 5432
  to_port           = 5432
  protocol          = "tcp"
  cidr_blocks       = [var.vpc_cidr_block]
  security_group_id = aws_security_group.baseline.id
}

resource "aws_security_group_rule" "egress_to_internet" {
  count = var.permit_internet_egress ? 1 : 0

  description       = "Permits outbound 443 to the internet"
  type              = "egress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.baseline.id
}

locals {
  service_connect_server = try(var.service_connect.server, null)
  service_connect_client_security_group_ids = toset(
    local.service_connect_server != null ? local.service_connect_server.allowed_client_security_group_ids : []
  )
}

resource "aws_security_group_rule" "ingress_from_service_connect_clients" {
  for_each = local.service_connect_client_security_group_ids

  description              = "Permit inbound from Service Connect clients to the proxy"
  type                     = "ingress"
  from_port                = local.service_connect_server.ingress_port
  to_port                  = local.service_connect_server.ingress_port
  protocol                 = "tcp"
  source_security_group_id = each.value
  security_group_id        = aws_security_group.baseline.id
}

resource "aws_security_group_rule" "service_connect_client_egress" {
  for_each = local.service_connect_client_security_group_ids

  description              = "Permit outbound to the ${var.application} Service Connect proxy"
  type                     = "egress"
  from_port                = local.service_connect_server.ingress_port
  to_port                  = local.service_connect_server.ingress_port
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.baseline.id
  security_group_id        = each.value
}
