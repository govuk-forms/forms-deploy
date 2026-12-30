# frozen_string_literal: true

require "colorize"
require "aws-sdk-sts"

# Helper methods for common operations
module Helpers
  ACCOUNT_IDS = {
    "498160065950" => "dev",
    "972536609845" => "staging",
    "443944947292" => "production",
  }.freeze

  DOMAINS = {
    "dev" => "dev.forms.service.gov.uk",
    "staging" => "staging.forms.service.gov.uk",
    "production" => "forms.service.gov.uk",
  }.freeze

  def ensure_aws_authenticated!
    Aws::STS::Client.new.get_caller_identity({})
  rescue Aws::Errors::ServiceError,
         Aws::Errors::MissingCredentialsError,
         Aws::Errors::MissingRegionError,
         Aws::Errors::InvalidLoginToken => e
    message = "You must be authenticated to run this command. Use --help for further instructions"
    abort "#{message.red}\n#{e.message}"
  end

  def fetch_environment
    if ENV["FORMS_ENV"].nil? || ENV["FORMS_ENV"].empty?
      sts = Aws::STS::Client.new
      account = sts.get_caller_identity({}).account
      ACCOUNT_IDS[account]
    else
      ENV["FORMS_ENV"]
    end
  end

  def forms_app_host(app, environment: nil)
    environment ||= fetch_environment
    domain = DOMAINS.fetch environment
    subdomain = {
      "admin" => "admin.",
      "product-page" => "",
      "runner" => "submit.",
    }.fetch app

    "#{subdomain}#{domain}"
  end
end
