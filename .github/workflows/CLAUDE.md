# Workflows

- Add a file a workflow reads or validates to that workflow's `paths` filters,
  including the workflow file itself and any check moved into it, so a PR
  touching only those files still runs the check. A workflow that starts on
  every PR, such as `terraform-ci.yml`, has no trigger-level filter, because a
  filter would leave its required status check pending. Add the new input to
  the change detection inside that workflow.
