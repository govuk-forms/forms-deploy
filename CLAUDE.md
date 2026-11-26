@AGENTS.md

## What this repo is

Terraform for GOV.UK Forms, driven by `make`. Each root under `infra/deployments` has its own state. `forms` is parameterised per environment (dev, staging, production). Per-environment values are in `tfvars` directories, which `support/invoke-terraform.sh` assembles per root. `deploy` is a single environment. `support/forms-cli` is for working with a running deployment, not for deploying it.

## Commands

```bash
make <env> <deployment>/<root> <action>   # e.g. make dev forms/rds plan (init, plan, apply, validate)
make fmt                                  # terraform fmt (CHANGED_FILES="a.tf b.tf" to narrow)
make lint                                 # checkov, tflint, spec, lint_ruby
make spec                                 # rspec
make lint_ruby                            # rubocop
```

## Gotchas

- Layers marked `manual: true` in `infra/deployments/running-order.yml` (the account layers) are listed but never applied by a pipeline.
- Most roots' `inputs.tf` and `versions.tf` are symlinks to shared files. Edit the target, not the link. `forms/account/inputs.tf` is a regular file with account-specific variables, so changes for that root go in it directly.
- Roots can have `pre-apply.sh` and `post-apply.sh` hooks (see `forms/rds`).
- Terraform and Ruby versions come from `.terraform-version` and the `.ruby-version` files, which mise reads, not from `.mise.toml`.
- `infra/deployments/integration` (`account`, `review`) holds the review-app setup. It isn't a normal environment, so check the `make` targets before assuming `make integration …` behaves like `dev`.
