# frozen_string_literal: true

require "utilities/helpers"

describe Helpers do
  let(:dummy_class) { Class.new { include Helpers } }

  describe "#ensure_aws_authenticated!" do
    let(:sts) { Aws::STS::Client.new(stub_responses: true) }

    before do
      allow(Aws::STS::Client).to receive(:new).and_return(sts)
    end

    [
      ["the credentials have expired", "ExpiredToken"],
      ["there are no credentials", Aws::Errors::MissingCredentialsError.new],
      ["there is no region", Aws::Errors::MissingRegionError.new],
      ["the login session has expired", Aws::Errors::InvalidLoginToken.new],
    ].each do |description, error|
      context "when #{description}" do
        it "prints a warning to stderr and exits with a failure status" do
          sts.stub_responses(:get_caller_identity, error)

          expect { dummy_class.new.ensure_aws_authenticated! }
            .to output(/You must be authenticated/).to_stderr
            .and raise_error(an_instance_of(SystemExit).and(having_attributes(status: 1)))
        end
      end
    end

    context "when authenticated" do
      it "does not exit" do
        expect { dummy_class.new.ensure_aws_authenticated! }.not_to raise_error
      end
    end
  end

  describe "forms_app_host" do
    [
      ["admin", "dev", "admin.dev.forms.service.gov.uk"],
      ["product-page", "production", "forms.service.gov.uk"],
      ["runner", "staging", "submit.staging.forms.service.gov.uk"],
    ].each do |app, environment, expected|
      it "returns the #{app} host name in #{environment}" do
        expect(dummy_class.new.forms_app_host(app, environment:)).to eq expected
      end
    end
  end
end
