# Infra

- A new resource needs its IAM grants in the same change. Add the service's
  mutating actions to a `forms_infra*` document in
  `infra/modules/deployer-access/policy.tf` so the pipeline's deployer role can
  create it, and add any queue, bucket or key a service uses to that service's
  task role policy. `forms/account` owns the deployer policy and is applied by
  hand, so apply it in each environment before the pipeline rolls out the
  change that needs the grant. Roots under `deploy/` are applied by hand and
  don't use that role.
