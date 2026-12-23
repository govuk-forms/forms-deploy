module "webhook_test_endpoint" {
  source = "./webhook_test_endpoint"

  domain_name            = "webhooks.tools.forms.service.gov.uk"
  route53_zone_id        = data.aws_route53_zone.tools_domain_zone.id
  alb_dns_name           = aws_lb.alb.dns_name
  alb_zone_id            = aws_lb.alb.zone_id
  alb_listener_arn       = aws_lb_listener.listener.arn
  listener_rule_priority = 200

  alarm_topic_arn = module.chatbot_well_known.infra_notifications_topic_arn
}
