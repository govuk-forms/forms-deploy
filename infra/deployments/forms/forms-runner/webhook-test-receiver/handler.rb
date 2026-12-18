require "json"

# Responses for each path, so we can test how forms-runner handles webhook
# endpoints that succeed and fail.
RESPONSES = {
  "/success" => 200,
  "/failure" => 400,
}.freeze

# rubocop:disable Lint/UnusedMethodArgument
def handle(event:, context:)
  # rubocop:enable Lint/UnusedMethodArgument
  path = event["rawPath"]
  status_code = RESPONSES.fetch(path, 404)

  puts({
    path:,
    method: event.dig("requestContext", "http", "method"),
    headers: event["headers"],
    body: event["body"],
    is_base64_encoded: event["isBase64Encoded"],
    response_status_code: status_code,
  }.to_json)

  {
    statusCode: status_code,
    headers: { "Content-Type" => "application/json" },
    body: { status: status_code }.to_json,
  }
end
