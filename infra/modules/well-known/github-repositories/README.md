# Well-Known GitHub Repositories Module

This module provides the `owner/name` identifiers of the GitHub repositories that pipelines and CodeBuild projects fetch through the GitHub connection.

IAM policies use these as `FullRepositoryId` conditions on the connection, and pipeline source actions use them as the repository to fetch. Both read from here so that they cannot drift apart.

## Usage

```hcl
module "github_repositories" {
  source = "../well-known/github-repositories"
}

# module.github_repositories.deploy    => "govuk-forms/forms-deploy"
# module.github_repositories.e2e_tests => "govuk-forms/forms-e2e-tests"
```
