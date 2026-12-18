variable "env_name" {
  type = string
}

variable "root_domain" {
  type        = string
  description = "The root domain for this deployment of GOV.UK Forms. For example: forms.service.gov.uk"
}

variable "sub_domain" {
  type        = string
  description = "The subdomain for this service."

  # We would like to validate that the sub_domain value ends with the root_domain value
  # but variable validation cannot refer to other variables prior to Terraform 1.9.
  #
  # When we are on Terraform 1.9, we should address this.
}

variable "internal_sub_domain" {
  type        = string
  description = "The internal subdomain for this service (e.g., admin.internal.forms.service.gov.uk)."
  nullable    = true
  default     = null
}

variable "listener_priority" {
  type        = number
  description = "The priority number for the load balancer listener rule that will be created. Numbers must be distinct across all invocations of this module in a deployment."
}

variable "include_domain_root_listener" {
  type        = bool
  description = "Whether an ALB listener should be created for the root domain as well as for the subdomain"
}

variable "application" {
  type        = string
  description = "The name of the application e.g. forms-admin"
  validation {
    condition     = contains(["forms-admin", "forms-runner", "forms-product-page"], var.application)
    error_message = "Valid values for application are: forms-admin, forms-runner, forms-product-page"
  }
}

variable "image" {
  type        = string
  description = "The image in ECR to deploy"
}

locals {
  # Memory (MiB) Fargate allows for each CPU value (CPU units).
  # https://docs.aws.amazon.com/AmazonECS/latest/developerguide/fargate-tasks-services.html
  fargate_memory_mib = {
    "256"   = [512, 1024, 2048]
    "512"   = range(1024, 4096 + 1, 1024)
    "1024"  = range(2048, 8192 + 1, 1024)
    "2048"  = range(4096, 16384 + 1, 1024)
    "4096"  = range(8192, 30720 + 1, 1024)
    "8192"  = range(16384, 61440 + 1, 4096)
    "16384" = range(32768, 122880 + 1, 8192)
  }
}

variable "cpu" {
  type        = string
  description = "The amount of CPU to provision in the ECS task."

  validation {
    condition     = contains(keys(local.fargate_memory_mib), tostring(var.cpu))
    error_message = "cpu must be one of ${join(", ", keys(local.fargate_memory_mib))}."
  }
}

variable "memory" {
  type        = string
  description = "The amount of memory to provision in the ECS task."

  validation {
    condition     = try(contains(lookup(local.fargate_memory_mib, tostring(var.cpu), []), tonumber(var.memory)), false)
    error_message = "memory ${var.memory} is not available with cpu ${var.cpu} on Fargate."
  }
}

variable "readonly_root_filesystem" {
  type        = bool
  description = "Whether the task's root filesystem should be made readonly"
}

variable "environment_variables" {
  type        = list(any)
  description = "Environment variables to set in the task environment"
  default     = []
}

variable "secrets" {
  type        = list(any)
  description = "Secret values to look up form SSM Parameter store and set in the task environment"
  default     = []
}

variable "container_port" {
  type        = number
  description = "The port that the container process listens on."
}

variable "permit_internet_egress" {
  type        = bool
  description = "If true then the app's security group will permit egress to the internet on port 443"
  default     = false
}

variable "permit_postgres_egress" {
  type        = bool
  description = "If true then the app's security group will permit egress to the postgres on port 5432"
  default     = false
}

variable "permit_redis_egress" {
  type        = bool
  description = "If true then the app's security group will permit egress to the redis on port 6379"
  default     = false
}

variable "ecs_task_role_policy_json" {
  type        = string
  description = "JSON policy to be attached to the ECS task role"
  default     = ""
}

variable "additional_task_role_assumers" {
  type        = list(string)
  description = "The list of IAM role ARNs who should be trusted to assume the ECS task role"
  default     = []
}

variable "pre_deploy_script" {
  type        = string
  description = <<EOF
Absolute path to a script to run before a new task definition is run. Arguments are given as environment variables

ECS_CLUSTER_ARN: The ECS cluster ARN
ECS_TASK_DEFINITION_ARN: The task definition ARN
ECS_TASK_NETWORK_CONFIGURATION: The network configuration to use when running the task
CONTAINER_DEFINITION_JSON: The task's container definition in JSON

If left empty, no script will be run.
EOF
  default     = ""
}

variable "scaling_rules" {
  type = object({
    min_capacity                                = number
    max_capacity                                = number
    p95_response_time_scaling_threshold_seconds = number
    scale_in_cooldown                           = number
    scale_out_cooldown                          = number
  })

  validation {
    condition     = var.scaling_rules.min_capacity > 0
    error_message = "scaling_rules.min_capacity must be greater than zero, so the service always has a task running."
  }

  validation {
    condition     = var.scaling_rules.min_capacity % 3 == 0 && var.scaling_rules.max_capacity % 3 == 0
    error_message = "scaling_rules.min_capacity and max_capacity must be whole numbers divisible by 3, so tasks spread evenly over three availability zones."
  }

  validation {
    condition     = var.scaling_rules.max_capacity >= var.scaling_rules.min_capacity
    error_message = "scaling_rules.max_capacity must be greater than or equal to min_capacity."
  }
}

variable "vpc_id" {
  type        = string
  description = "The VPC ID in which the ECS services reside"
}

variable "vpc_cidr_block" {
  description = "The CIDR block of the VPC"
  type        = string
}

variable "private_subnet_ids" {
  type        = list(string)
  description = "The list of private subnet ids used in the ECS service network configuration"
}

variable "alb_arn_suffix" {
  type        = string
  description = "The suffix of the Application Load Balancer ARN. Used with CloudWatch metrics"
}

variable "alb_listener_arn" {
  type        = string
  description = "The ARN of the load balancer listener to which the application will be attached"
}

variable "internal_alb_listener_arn" {
  type        = string
  description = "The ARN of the internal load balancer listener to which the application will be attached"
  nullable    = true
  default     = null
}

variable "ecs_cluster_arn" {
  type        = string
  description = "The arn for the ECS cluster"
}

variable "cloudfront_secret" {
  type        = string
  description = "The secret header value that CloudFront sends to verify requests"
  sensitive   = true
}

variable "kinesis_subscription_role_arn" {
  description = "The arn of the role that is allowed to subscribe to the kinesis stream"
  type        = string
}

variable "enable_opentelemetry" {
  type        = bool
  description = "Enable AWS Distro for OpenTelemetry (ADOT) collector sidecar and enable OpenTelemetry in the application. Traces are exported to X-Ray; metrics are exported to CloudWatch via the OTLP endpoint."
  default     = false
}

variable "adot_sidecar_cpu" {
  type        = number
  description = "CPU units to allocate to ADOT sidecar (default: 256 = 0.25 vCPU)"
  default     = 256
}

variable "adot_sidecar_memory" {
  type        = number
  description = "Memory in MB to allocate to ADOT sidecar"
  default     = 512
}

variable "adot_image" {
  type        = string
  description = "ADOT collector container image URI"
  default     = "public.ecr.aws/aws-observability/aws-otel-collector:v0.51.0" # Latest as-of 2026-08-31
}

variable "opentelemetry_head_sampler_ratio" {
  type        = string
  description = "Sampling ratio configuration in OpenTelemetry. This tells the Ruby SDK to sample spans such that only this ratio of traces gets exported. This assumes we are using a `TraceIdRatioBased` sampler. By default all spans are sampled"
  default     = "1"
}

variable "adot_drop_span_expressions" {
  type        = list(string)
  description = "OTTL span expressions for the filter/drop_spans processor. Matching spans are dropped before export to X-Ray. An empty list disables the filter entirely."
  default     = []
}

variable "healthcheck" {
  type = object({
    command     = list(string)
    interval    = number
    timeout     = optional(number)
    retries     = number
    startPeriod = number
  })
  description = "The health check configuration for the ECS task. If not provided, the task will not have a health check configured."
  default     = null
}

variable "service_connect" {
  type = object({
    namespace_arn = string
    server = optional(object({
      discovery_name                    = string
      ingress_port                      = number
      allowed_client_security_group_ids = list(string)
    }))
  })
  description = <<EOF
Joins the service to an ECS Service Connect namespace, so it can call servers in the namespace by name. If null, the service doesn't use Service Connect.

namespace_arn: The ARN of the Cloud Map namespace to join.
server: If set, other services in the namespace can call this one at http://<discovery_name>.
  discovery_name: The name clients use to call this service.
  ingress_port: The port the Service Connect proxy listens on. It differs from container_port so that load balancer traffic still reaches the app directly.
  allowed_client_security_group_ids: Security groups whose tasks may call this service through the proxy.
EOF
  default     = null

  validation {
    condition     = try(var.service_connect.server.ingress_port, null) != var.container_port
    error_message = "service_connect.server.ingress_port must differ from container_port, so that load balancer traffic bypasses the Service Connect proxy."
  }
}

variable "additional_security_group_ids" {
  type        = list(string)
  description = "Security groups to attach to the service's tasks as well as the one this module creates"
  default     = []
}
