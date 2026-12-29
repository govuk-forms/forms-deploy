require "base64"
require "json"
require "stringio"
require "spec_helper"

require_relative "../handler"

describe "#handler" do
  let(:path) { "/secret-token/" }
  let(:body) { '{"form_id":"1"}' }
  let(:is_base64_encoded) { false }

  let(:event) do
    {
      "httpMethod" => "POST",
      "path" => path,
      "queryStringParameters" => { "a" => "1" },
      "headers" => {
        "content-type" => "application/json",
        "webhook-id" => "msg_1",
        "webhook-signature" => "v1,abc",
        # The client sent its own X-Forwarded-For, and the ALB appended the
        # address that connected to it
        "x-forwarded-for" => "198.51.100.1, 203.0.113.1",
      },
      "body" => body,
      "isBase64Encoded" => is_base64_encoded,
    }
  end

  def call_handler
    response = nil
    output = capture_stdout { response = handler(event:, context: nil) }
    [response, JSON.parse(output)]
  end

  def capture_stdout
    original = $stdout
    $stdout = StringIO.new
    yield
    $stdout.string
  ensure
    $stdout = original
  end

  it "returns 200 for the root path" do
    response, = call_handler
    expect(response[:statusCode]).to eq 200
  end

  it "logs the request" do
    _, log = call_handler
    expect(log).to include(
      "method" => "POST",
      "query" => { "a" => "1" },
      "source_ip" => "203.0.113.1",
      "body" => body,
      "body_truncated" => false,
      "response_status" => 200,
    )
    expect(log["headers"]).to include("webhook-id" => "msg_1", "webhook-signature" => "v1,abc")
  end

  it "does not log the token" do
    _, log = call_handler
    expect(log["path"]).to eq "/"
    expect(JSON.generate(log)).not_to include "secret-token"
  end

  context "when the path asks for a status code" do
    let(:path) { "/secret-token/status/503" }

    it "returns that status code" do
      response, log = call_handler
      expect(response[:statusCode]).to eq 503
      expect(log["path"]).to eq "/status/503"
    end
  end

  context "when the status code is out of range" do
    let(:path) { "/secret-token/status/100" }

    it "returns 400" do
      response, = call_handler
      expect(response[:statusCode]).to eq 400
    end
  end

  context "when the path is not recognised" do
    let(:path) { "/secret-token/other" }

    it "returns 404" do
      response, = call_handler
      expect(response[:statusCode]).to eq 404
    end
  end

  context "when the body is base64 encoded" do
    let(:body) { Base64.strict_encode64('{"form_id":"1"}') }
    let(:is_base64_encoded) { true }

    it "logs the decoded body" do
      _, log = call_handler
      expect(log["body"]).to eq '{"form_id":"1"}'
    end
  end

  context "when the body is larger than the logging limit" do
    let(:body) { "a" * (MAX_LOGGED_BODY_BYTES + 1) }

    it "logs a truncated body" do
      _, log = call_handler
      expect(log["body"].bytesize).to eq MAX_LOGGED_BODY_BYTES
      expect(log["body_truncated"]).to be true
    end
  end

  context "when the body is not valid UTF-8" do
    let(:body) { Base64.strict_encode64("\xFF\xFEabc".b) }
    let(:is_base64_encoded) { true }

    it "logs the body with invalid bytes replaced" do
      response, log = call_handler
      expect(response[:statusCode]).to eq 200
      expect(log["body"]).to end_with "abc"
    end
  end
end
