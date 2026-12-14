data "aws_caller_identity" "current" {}
locals {
  sub_domain                  = "admin.${var.root_domain}"
  internal_sub_domain         = "admin.internal.${var.root_domain}"
  image                       = var.image_tag == null ? null : "${var.container_registry}/forms-admin-deploy:${var.image_tag}"
  maintenance_mode_bypass_ips = join(", ", module.common_values.vpn_ip_addresses)
  # Created by the analytics module in the health root
  form_snapshots_stream_name = "form-snapshots-${var.env_name}"
  auth_credentials = {
    _ = [], # just in case we have a "null" previous auth provider
    basic_auth = [
      {
        name      = "SETTINGS__BASIC_AUTH__USERNAME",
        valueFrom = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/forms-admin-${var.env_name}/basic-auth/username"
      },
      {
        name      = "SETTINGS__BASIC_AUTH__PASSWORD",
        valueFrom = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/forms-admin-${var.env_name}/basic-auth/password"
      }
    ],
    auth0 = [
      {
        name      = "SETTINGS__AUTH0__CLIENT_ID",
        valueFrom = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/forms-admin-${var.env_name}/auth0/client-id"
      },
      {
        name      = "SETTINGS__AUTH0__CLIENT_SECRET",
        valueFrom = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/forms-admin-${var.env_name}/auth0/client-secret"
      },
      {
        name      = "SETTINGS__AUTH0__E2E_CLIENT_ID",
        valueFrom = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/forms-admin-${var.env_name}/auth0/e2e-client-id"
      },
      {
        name      = "SETTINGS__AUTH0__E2E_CLIENT_SECRET",
        valueFrom = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/forms-admin-${var.env_name}/auth0/e2e-client-secret"
      },
      {
        name      = "SETTINGS__AUTH0__DOMAIN",
        valueFrom = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/forms-admin-${var.env_name}/auth0/domain"
      }
    ]
  }
  container_port = 3000

  # The Service Connect proxy listens on its own port, so that load balancer
  # traffic reaches the app on container_port without passing through it
  service_connect_port = 3443

  # Clients call forms-admin at http://forms-admin through Service Connect
  service_connect_discovery_name = "forms-admin"
}

module "common_values" {
  source = "../common-values"
}

data "aws_iam_policy_document" "ecs_task_role_permissions" {
  statement {
    actions = [
      "cloudwatch:GetMetricStatistics"
    ]
    resources = ["*"]
    effect    = "Allow"
  }

  statement {
    actions = [
      "s3:PutObject",
      "s3:GetObject",
      "s3:DeleteObject"
    ]
    resources = ["arn:aws:s3:::${var.assets_bucket_name}/assets/brands/*"]
    effect    = "Allow"
  }

  statement {
    actions = [
      "s3:ListBucket"
    ]
    resources = ["arn:aws:s3:::${var.assets_bucket_name}"]
    effect    = "Allow"
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["assets/brands/*"]
    }
  }

  # The stream is created by the analytics module in the health root. The ARN
  # is built from its name so this root doesn't need the health root's state.
  statement {
    sid       = "PutFormSnapshots"
    actions   = ["firehose:PutRecordBatch"]
    resources = ["arn:aws:firehose:eu-west-2:${data.aws_caller_identity.current.account_id}:deliverystream/${local.form_snapshots_stream_name}"]
    effect    = "Allow"
  }
}

module "ecs_service" {
  source                           = "../ecs-service"
  env_name                         = var.env_name
  application                      = "forms-admin"
  enable_opentelemetry             = var.enable_opentelemetry
  opentelemetry_head_sampler_ratio = var.opentelemetry_head_sampler_ratio
  root_domain                      = var.root_domain
  sub_domain                       = local.sub_domain
  internal_sub_domain              = local.internal_sub_domain
  listener_priority                = 301
  include_domain_root_listener     = false
  image                            = local.image
  cpu                              = var.cpu
  memory                           = var.memory
  readonly_root_filesystem         = true
  container_port                   = local.container_port
  permit_internet_egress           = true
  permit_postgres_egress           = true
  vpc_id                           = var.vpc_id
  vpc_cidr_block                   = var.vpc_cidr_block
  private_subnet_ids               = var.private_subnet_ids
  alb_arn_suffix                   = var.alb_arn_suffix
  alb_listener_arn                 = var.alb_listener_arn
  internal_alb_listener_arn        = var.internal_alb_listener_arn
  ecs_cluster_arn                  = var.ecs_cluster_arn
  cloudfront_secret                = var.cloudfront_secret

  service_connect = {
    namespace_arn = var.service_connect_namespace_arn
    server = {
      discovery_name                    = local.service_connect_discovery_name
      ingress_port                      = local.service_connect_port
      allowed_client_security_group_ids = var.service_connect_client_security_group_ids
    }
  }

  kinesis_subscription_role_arn = var.kinesis_subscription_role_arn

  scaling_rules = {
    min_capacity                                = var.min_capacity
    max_capacity                                = var.max_capacity
    p95_response_time_scaling_threshold_seconds = 1
    scale_in_cooldown                           = 180
    scale_out_cooldown                          = 60
  }

  healthcheck = {
    command     = ["CMD-SHELL", "wget -O - 'http://localhost:${local.container_port}/up' || exit 1"]
    interval    = 30
    retries     = 5
    startPeriod = 180
  }

  ecs_task_role_policy_json = data.aws_iam_policy_document.ecs_task_role_permissions.json

  environment_variables = [
    {
      name  = "RACK_ENV",
      value = "production"
    },
    {
      name  = "RAILS_ENV",
      value = "production"
    },
    {
      name  = "SETTINGS__FORMS_PRODUCT_PAGE__URL",
      value = var.product_page_base_url
    },
    {
      name  = "SETTINGS__FORMS_RUNNER__URL",
      value = var.runner_base_url
    },
    {
      # Rails rejects requests for hosts it doesn't recognise, and clients
      # calling through Service Connect send the discovery name as the host
      name  = "ALLOWED_HOST_PATTERNS",
      value = local.service_connect_discovery_name
    },
    {
      name  = "SETTINGS__AUTH_PROVIDER",
      value = var.auth_provider
    },
    {
      name  = "GOVUK_APP_DOMAIN",
      value = var.govuk_app_domain
    },
    {
      name  = "SETTINGS__SENTRY__ENVIRONMENT",
      value = "aws-${var.env_name}"
    },
    {
      name  = "SETTINGS__MAINTENANCE_MODE__ENABLED",
      value = var.enable_maintenance_mode
    },
    {
      name  = "SETTINGS__MAINTENANCE_MODE__BYPASS_IPS",
      value = local.maintenance_mode_bypass_ips
    },
    {
      name  = "SETTINGS__FORMS_ENV",
      value = var.env_name
    },
    {
      name  = "SETTINGS__CLOUDWATCH_METRICS_ENABLED",
      value = var.cloudwatch_metrics_enabled
    },
    {
      name  = "SETTINGS__ANALYTICS_ENABLED",
      value = var.analytics_enabled
    },
    {
      name  = "SETTINGS__ACT_AS_USER_ENABLED",
      value = var.act_as_user_enabled
    },
    {
      name  = "SETTINGS__FEATURES__SAVE_AND_RETURN",
      value = var.save_and_return_enabled
    },
    {
      name  = "SETTINGS__AWS__ASSETS_S3_BUCKET_NAME",
      value = var.assets_bucket_name
    },
    {
      name  = "SETTINGS__ANALYTICS__FORM_SNAPSHOTS_STREAM_NAME",
      value = local.form_snapshots_stream_name
    },
  ]

  secrets = flatten([
    {
      name      = "SETTINGS__GOVUK_NOTIFY__API_KEY",
      valueFrom = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/forms-admin-${var.env_name}/notify-api-key"
    },
    {
      name      = "DATABASE_URL",
      valueFrom = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/forms-admin-${var.env_name}/database/url"
    },
    {
      name      = "SETTINGS__SENTRY__DSN",
      valueFrom = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/forms-admin-${var.env_name}/sentry/dsn"
    },
    {
      name      = "SECRET_KEY_BASE",
      valueFrom = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/forms-admin-${var.env_name}/secret-key-base"
    },
    {
      name      = "SETTINGS__MAILCHIMP__API_KEY"
      valueFrom = aws_ssm_parameter.mailchimp_api_key.arn
    },
    lookup(local.auth_credentials, var.auth_provider, []),
    lookup(local.auth_credentials, coalesce(var.previous_auth_provider, "_"), [])
  ])
}

resource "aws_lb_listener_rule" "block_api_access" {
  listener_arn = var.alb_listener_arn
  priority     = 300

  action {
    type = "fixed-response"

    fixed_response {
      content_type = "text/plain"
      message_body = "Forbidden"
      status_code  = "403"
    }
  }

  condition {
    path_pattern {
      values = ["/api/*", "/api"]
    }
  }

  condition {
    host_header {
      values = [local.sub_domain]
    }
  }

}
