locals {
  admin        = "govuk-forms/forms-admin"
  runner       = "govuk-forms/forms-runner"
  product_page = "govuk-forms/forms-product-page"
  deploy       = "govuk-forms/forms-deploy"
  e2e_tests    = "govuk-forms/forms-e2e-tests"
}

output "admin" {
  value = local.admin
}

output "runner" {
  value = local.runner
}

output "product_page" {
  value = local.product_page
}

output "deploy" {
  value = local.deploy
}

output "e2e_tests" {
  value = local.e2e_tests
}

# Every repository the GitHub connection's app is installed on. A role that
# fetches from GitHub should be limited to the repositories it needs, not
# given this list.
output "all" {
  value = [local.admin, local.runner, local.product_page, local.deploy, local.e2e_tests]
}
