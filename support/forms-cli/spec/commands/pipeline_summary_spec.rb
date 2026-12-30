# frozen_string_literal: true

require "commands/pipeline_summary"
require_relative "../fixtures/codepipeline"

describe PipelineSummary do
  context "when not authenticated" do
    it "prompts the user to authenticate and exits with a failure status" do
      allow(Aws::STS::Client).to receive(:new).and_raise(Aws::Errors::MissingCredentialsError)

      expect { described_class.new.run }
        .to output(/You must be authenticated/).to_stderr
        .and raise_error(an_instance_of(SystemExit).and(having_attributes(status: 1)))
    end

    context "when authenticated" do
      let(:printer_mock) do
        printer_mock = instance_double(Printer)

        allow(printer_mock)
          .to receive(:print_table)

        printer_mock
      end

      before do
        allow_any_instance_of(Helpers) # rubocop:todo RSpec/AnyInstance
          .to receive(:ensure_aws_authenticated!)

        allow(Printer)
          .to receive(:new)
          .and_return(printer_mock)

        codepipeline_stub = instance_double(Aws::CodePipeline::Client)
        allow(Aws::CodePipeline::Client)
          .to receive(:new)
          .and_return(codepipeline_stub)

        allow(codepipeline_stub).to receive_messages(
          list_pipelines: CodePipelineFixtures.list_pipelines,
          get_pipeline_state: CodePipelineFixtures.get_pipeline_state,
        )
      end

      it "prints all of the pipeline summaries" do
        expected_actions = [
          { stage_name: "stage-one",
            action_name: "action-one",
            status: "Succeeded",
            time: Time.parse("2023-01-01 00:00:00 +0000") },
          { stage_name: "stage-one",
            action_name: "action-two",
            status: "Succeeded",
            time: Time.parse("2023-01-01 00:00:00 +0000") },
          { stage_name: "stage-two",
            action_name: "action-one",
            status: "Succeeded",
            time: Time.parse("2023-01-01 00:00:00 +0000") },
        ]
        described_class.new.run

        expect(printer_mock)
          .to have_received(:print_table)
          .with(/pipeline-*/, expected_actions)
          .exactly(3).times
      end

      it "filters pipelines" do
        stub_const("ARGV", ["--filter", "pipeline-one"])
        described_class.new.run

        expect(printer_mock)
          .to have_received(:print_table)
          .with("pipeline-one", anything)
      end
    end
  end
end
