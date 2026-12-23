resource "aws_wafv2_ip_set" "system_egress_ips" {
  provider = aws.us-east-1

  name               = "${var.environment_name}-system-egress-ips"
  description        = "Egress IPs for ${var.environment_name} environment"
  scope              = "CLOUDFRONT"
  ip_address_version = "IPV4"

  addresses = [for ip in var.nat_gateway_egress_ips : "${ip}/32"]
}

resource "aws_wafv2_ip_set" "rate_limit_bypass_cidrs" {
  provider = aws.us-east-1

  name               = "${var.environment_name}-rate-limit-bypass-cidrs"
  description        = "List of CIDR blocks we allow to bypass rate limiting rules. This is used to allow the penetration testers to carry out tests that would otherwise get them rate limited."
  scope              = "CLOUDFRONT"
  ip_address_version = "IPV4"

  addresses = var.rate_limit_bypass_cidrs
}

resource "aws_wafv2_ip_set" "ips_to_block" {
  provider = aws.us-east-1

  name               = "${var.environment_name}-ips-to-block"
  description        = "Origin IPs to block for ${var.environment_name} environment"
  scope              = "CLOUDFRONT"
  ip_address_version = "IPV4"

  addresses = var.ips_to_block
}

resource "aws_wafv2_regex_pattern_set" "file_upload_paths" {
  provider = aws.us-east-1

  name        = "${var.environment_name}-file-upload-paths"
  description = "Paths that handle file uploads. These are allowed through all WAF rules to bypass the 8KB limit and other rules that may block requests based on the file content."
  scope       = "CLOUDFRONT"

  # File uploads when filling out a form: /:mode/:form_id/:form_slug(.locale)/:page_slug/upload-file
  regular_expression {
    regex_string = "^/(?:preview-draft|preview-archived|preview-live|form)/\\d+/[\\w-]+(\\.(cy|en))?/[a-zA-Z\\d]+/upload-file$"
  }

  # Brand asset uploads in the admin app: POST /brands creates a brand, POST /brands/:id updates one
  regular_expression {
    regex_string = "^/brands(?:/\\d+)?$"
  }

  # Upload CSV of Welsh translations
  regular_expression {
    regex_string = "^/forms/\\d+/welsh-translation-upload$"
  }
}

resource "aws_wafv2_regex_pattern_set" "body_size_limit_exempt_paths" {
  provider = aws.us-east-1

  name        = "${var.environment_name}-body-size-limit-exempt-paths"
  description = "Paths that are exempt from the 8 KB request body limit in AWSManagedRulesCommonRuleSet. Request size limits should be enforced at the application layer for these endpoints."
  scope       = "CLOUDFRONT"

  # Bulk options upload when creating or editing a selection question in the admin app
  regular_expression {
    regex_string = "^/forms/\\d+/pages/(?:new|\\d+/edit)/selection/bulk-options$"
  }

  # Guidance for adding/editing a question in the admin app
  regular_expression {
    regex_string = "^/forms/\\d+/pages/(?:new|\\d+/edit)/guidance-preview$"
  }

  # Adding Welsh translations for a form in the admin app
  regular_expression {
    regex_string = "^/forms/\\d+/welsh-translation$"
  }

  # Editing question routes in the admin app
  regular_expression {
    regex_string = "^/forms/\\d+/routes$"
  }

  # Changing question order in the admin app
  regular_expression {
    regex_string = "^/forms/\\d+/pages/change-order$"
  }

  # forms-runner path for submitting answers - except file uploads which have a dedicated path
  # /:mode/:form_id/:form_slug(.locale)/:page_slug(/:answer_index)
  regular_expression {
    regex_string = "^/(?:preview-draft|preview-archived|preview-live|form)/\\d+/[\\w-]+(\\.(cy|en))?/[a-zA-Z\\d]+(?:/\\d+)?$"
  }
}

resource "aws_wafv2_web_acl" "this" {
  #checkov:skip=CKV_AWS_192:We don't use log4j
  provider = aws.us-east-1

  name        = "cloudfront_waf_${var.environment_name}"
  description = "AWS WAF for the CloudFront Distribution"
  scope       = "CLOUDFRONT"

  default_action {
    allow {}
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "OriginIPRateLimit"
    sampled_requests_enabled   = false
  }

  # For an emergency rule at priority 0 or 1 to return, for example:
  #   action {
  #     block {
  #       custom_response {
  #         response_code            = 503
  #         custom_response_body_key = "maintenance"
  #       }
  #     }
  #   }
  # The content must stay under the WAF limit of 4 KB.
  custom_response_body {
    key          = "maintenance"
    content      = chomp(file("${path.module}/maintenance.html"))
    content_type = "TEXT_HTML"
  }

  lifecycle {
    create_before_destroy = true
  }

  rule {
    name     = "allow_egress_ips_of_${var.environment_name}_env"
    priority = 70

    action {
      allow {}
      # Stop processing
    }

    # Webhook requests leave through the same NAT gateways, but their URLs are chosen by form creators, so they must
    # go through the same rules as any other request. forms-runner sends a webhook-id header with every webhook.
    statement {
      and_statement {
        statement {
          ip_set_reference_statement {
            arn = aws_wafv2_ip_set.system_egress_ips.arn
          }
        }
        statement {
          not_statement {
            statement {
              size_constraint_statement {
                comparison_operator = "GT"
                size                = 0
                field_to_match {
                  single_header {
                    name = "webhook-id"
                  }
                }
                text_transformation {
                  priority = 0
                  type     = "NONE"
                }
              }
            }
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.environment_name}_env_system_ips_allowed"
      sampled_requests_enabled   = false
    }
  }

  rule {
    # The WAF cannot block request bodies larger than 16KB selectively based on size, except using the Content-Length
    # header which can be spoofed and so is ineffective. We don't apply other rules as rules such as the XSS rule are
    # likely to return false positives for files.
    name     = "allow_file_upload_paths"
    priority = 20

    action {
      allow {}
      # Stop processing - no WAF rules are applied
    }

    statement {
      regex_pattern_set_reference_statement {
        arn = aws_wafv2_regex_pattern_set.file_upload_paths.arn
        field_to_match {
          uri_path {}
        }
        text_transformation {
          priority = 1
          type     = "LOWERCASE"
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "FileUploadPaths"
      sampled_requests_enabled   = false
    }
  }

  rule {
    name     = "AWSManagedRulesCommonRuleSet"
    priority = 30

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesCommonRuleSet"
        vendor_name = "AWS"

        # Counted rather than blocked so that the paths in body_size_limit_exempt_paths
        # can be excluded; the block is applied by BlockOversizeBody below
        rule_action_override {
          name = "SizeRestrictions_BODY"
          action_to_use {
            count {}
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "AWSManagedRulesCommonRuleSetMetric"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "AWS-AWSManagedRulesAmazonIpReputationList"
    priority = 40

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesAmazonIpReputationList"

        rule_action_override {
          action_to_use {
            block {}
          }

          name = "AWSManagedIPDDoSList"
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "AWS-AWSManagedRulesAmazonIpReputationList"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "AWS-AWSManagedRulesKnownBadInputsRuleSet"
    priority = 50
    override_action {
      none {}
    }
    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
        vendor_name = "AWS"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "AWS-AWSManagedRulesKnownBadInputsRuleSet"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "BlockOversizeBody"
    priority = 60

    action {
      block {}
    }

    statement {
      and_statement {
        statement {
          label_match_statement {
            scope = "LABEL"
            key   = "awswaf:managed:aws:core-rule-set:SizeRestrictions_Body"
          }
        }
        statement {
          not_statement {
            statement {
              regex_pattern_set_reference_statement {
                arn = aws_wafv2_regex_pattern_set.body_size_limit_exempt_paths.arn
                field_to_match {
                  uri_path {}
                }
                text_transformation {
                  priority = 1
                  type     = "LOWERCASE"
                }
              }
            }
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "BlockOversizeBody"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "AWS-AWSManagedRulesAntiDDoSRuleSet"
    priority = 80

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesAntiDDoSRuleSet"
        vendor_name = "AWS"

        managed_rule_group_configs {
          aws_managed_rules_anti_ddos_rule_set {
            sensitivity_to_block = "LOW"

            client_side_action_config {
              challenge {
                usage_of_action = "ENABLED"
                sensitivity     = "HIGH"

                dynamic "exempt_uri_regular_expression" {
                  for_each = var.anti_ddos_exempt_uri_regular_expressions
                  content {
                    regex_string = exempt_uri_regular_expression.value
                  }
                }
              }
            }
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "AWS-AWSManagedRulesAntiDDoSRuleSet"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "OriginIPRateLimit"
    priority = 100

    action {
      block {}
    }

    statement {
      rate_based_statement {
        limit              = var.ip_rate_limit
        aggregate_key_type = "IP"

        scope_down_statement {
          not_statement {
            statement {
              ip_set_reference_statement {
                arn = aws_wafv2_ip_set.rate_limit_bypass_cidrs.arn
              }
            }
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "OriginIPRateLimit"
      sampled_requests_enabled   = false
    }
  }

  rule {
    name     = "OriginIPBlock"
    priority = 10

    action {
      block {}
    }

    statement {
      ip_set_reference_statement {
        arn = aws_wafv2_ip_set.ips_to_block.arn
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.environment_name}_ips_blocked"
      sampled_requests_enabled   = false
    }

  }
}

resource "aws_cloudwatch_log_group" "waf" {
  #checkov:skip=CKV_AWS_338:We're happy with 30 days retention for now
  #checkov:skip=CKV_AWS_158:Amazon managed SSE is sufficient.
  provider          = aws.us-east-1
  name              = "aws-waf-logs-${var.environment_name}"
  retention_in_days = 30
}

module "cribl_well_known" {
  source = "../well-known/cribl"
}


resource "aws_cloudwatch_log_subscription_filter" "waf" {
  provider = aws.us-east-1

  name = "via-cribl-to-splunk"

  log_group_name = aws_cloudwatch_log_group.waf.name

  filter_pattern  = ""
  destination_arn = module.cribl_well_known.kinesis_destination_arns["us-east-1"]
  distribution    = "ByLogStream"
  role_arn        = var.kinesis_subscription_role_arn
}


resource "aws_wafv2_web_acl_logging_configuration" "this" {
  provider                = aws.us-east-1
  log_destination_configs = [aws_cloudwatch_log_group.waf.arn]
  resource_arn            = aws_wafv2_web_acl.this.arn

  logging_filter {
    default_behavior = "DROP"

    filter {
      behavior    = "KEEP"
      requirement = "MEETS_ANY"

      condition {
        action_condition {
          action = "BLOCK"
        }
      }
      condition {
        action_condition {
          action = "COUNT"
        }
      }
    }
  }
}
