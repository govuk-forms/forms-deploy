variable "domain_name" {
  type        = string
  description = "The domain name the endpoint is served on. The ALB's certificate must cover it"
}

variable "route53_zone_id" {
  type        = string
  description = "The ID of the Route 53 hosted zone to create the endpoint's DNS record in"
}

variable "alb_dns_name" {
  type        = string
  description = "The DNS name of the ALB that serves the endpoint"
}

variable "alb_zone_id" {
  type        = string
  description = "The hosted zone ID of the ALB that serves the endpoint"
}

variable "alb_listener_arn" {
  type        = string
  description = "The ARN of the ALB's HTTPS listener to add the endpoint's rule to"
}

variable "listener_rule_priority" {
  type        = number
  description = "The priority of the endpoint's listener rule. It must be unique on the listener"
}

variable "alarm_topic_arn" {
  type        = string
  description = "The ARN of the SNS topic to notify if the endpoint gets much more traffic than testing would send"
}
