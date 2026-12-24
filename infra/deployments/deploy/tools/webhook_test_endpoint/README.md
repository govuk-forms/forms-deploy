# Webhook test endpoint

A public endpoint for testing sending webhooks from any of our environments,
or from your machine. It logs every request it receives and returns a status
code chosen by the path.

It runs as a Lambda behind the tools ALB, and logs to the
`/aws/lambda/webhook-test-endpoint` log group in the deploy account for 7
days. Only the first 4 KB of each request body is logged. Requests can contain
submission data, so in production only send test forms to it.

If it gets more than 500 requests in an hour, an alarm notifies the infra
notifications channel, as the token may have leaked.

## Getting the URL

The URL includes a secret token. Requests without it get the ALB's default
response and never reach the Lambda. With access to the deploy account, get the
URL with:

```bash
gds aws forms-deploy-readonly -- aws ssm get-parameter --name /tools/webhook-test-endpoint/url --with-decryption --query Parameter.Value --output text
```

## Paths

- `<url>` returns 200
- `<url>status/<code>` returns `<code>`, for codes from 200 to 599
- any other path under `<url>` returns 404

## Changing the token

Run this from the root of this repo, then update the webhook URL on any test
forms that use the endpoint:

```bash
TF_CLI_ARGS_apply="-replace=module.webhook_test_endpoint.random_password.token" \
  gds aws forms-deploy-admin -- make deploy deploy/tools apply
```

## Tests

```bash
cd lambda
bundle install
bundle exec rspec
```

## Deploying

Changes to `handler.rb` are deployed when `deploy/tools` is applied, which is
done manually (see
[Applying Terraform manually](../../../../README.md#applying-terraform-manually)).
