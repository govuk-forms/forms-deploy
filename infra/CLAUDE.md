# Infra

- A new resource needs its IAM grants in the same change. Add the service's
  mutating actions to a `forms_infra*` document in
  `infra/modules/deployer-access/policy.tf` so the pipeline's deployer role can
  create it, and add any queue, bucket or key a service uses to that service's
  task role policy. `forms/account` owns the deployer policy and is applied by
  hand, so apply it in each environment before the pipeline rolls out the
  change that needs the grant. Roots under `deploy/` are applied by hand and
  don't use that role.

- Add `depends_on` when a resource's creation is checked against something
  Terraform cannot see through a reference: the resource that attaches
  the target group to the load balancer for an `aws_ecs_service` with a
  `load_balancer` block (an `aws_lb_listener`, or an `aws_lb_listener_rule` when
  the service sits behind one), and the `aws_iam_role_policy`
  for a Firehose stream or Lambda that references only the role ARN.

- Read an output that another root has only just started exporting with
  `try(data.terraform_remote_state.<root>.outputs.<name>, <default>)`, so `plan`
  works before that root is applied.
