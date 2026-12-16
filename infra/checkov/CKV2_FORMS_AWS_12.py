from checkov.common.models.enums import CheckResult, CheckCategories
from checkov.terraform.checks.resource.base_resource_check import BaseResourceCheck


class CKV2_FORMS_AWS_12(BaseResourceCheck):
    def __init__(self):
        super().__init__(
            name="Check that CloudWatch alarms set actions_enabled, so an environment can switch notifications off (use var.enable_alert_actions)",
            id="CKV2_FORMS_AWS_12",
            categories=[CheckCategories.CONVENTION],
            supported_resources=[
                "aws_cloudwatch_metric_alarm",
                "aws_cloudwatch_composite_alarm",
            ],
        )

    def scan_resource_conf(self, conf):
        # Only forms/health alarms notify a team through an environment switch. The deploy account is a single environment, and ecs-service alarms trigger autoscaling.
        path = self.entity_path or ""
        if "/deployments/forms/health/" not in path:
            return CheckResult.UNKNOWN
        # An alarm with no actions notifies nobody, so there is nothing to switch off.
        actions = conf.get("alarm_actions")
        if not actions or actions[0] in ([], None, ""):
            return CheckResult.PASSED
        # Terraform defaults actions_enabled to true, so omitting it sends
        # notifications from every environment.
        if "actions_enabled" in conf:
            return CheckResult.PASSED
        return CheckResult.FAILED


check = CKV2_FORMS_AWS_12()
