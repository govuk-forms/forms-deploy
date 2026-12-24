# Receives test webhook requests from the ALB, logs them and returns a status code chosen by the request path
#
# The ALB only forwards requests whose path starts with the secret token, so
# the first path segment is always the token. The rest of the path picks the
# response:
#
#   /<token>/              returns 200
#   /<token>/status/<code> returns <code>, for codes from 200 to 599
require "base64"
require "json"

MAX_LOGGED_BODY_BYTES = 4 * 1024

def handler(event:, context:) # rubocop:disable Lint/UnusedMethodArgument
  path = path_without_token(event["path"])
  body, body_truncated = logged_body(event)
  status = response_status(path)

  puts JSON.generate({
    message: "Webhook test request received",
    method: event["httpMethod"],
    path:,
    query: event["queryStringParameters"] || {},
    headers: event["headers"] || {},
    source_ip: source_ip(event),
    body:,
    body_truncated:,
    response_status: status,
  })

  {
    statusCode: status,
    statusDescription: "#{status} #{status_text(status)}",
    headers: { "Content-Type" => "application/json" },
    body: JSON.generate({ status: }),
    isBase64Encoded: false,
  }
end

# The ALB appends the IP of the client that connected to it to any
# X-Forwarded-For header the client sent, so only the last entry can be trusted
def source_ip(event)
  event.dig("headers", "x-forwarded-for")&.split(",")&.last&.strip
end

def path_without_token(path)
  segments = path.to_s.split("/").reject(&:empty?)
  "/#{segments.drop(1).join('/')}"
end

def response_status(path)
  case path
  when "/"
    200
  when %r{\A/status/(\d{3})\z}
    code = Regexp.last_match(1).to_i
    code.between?(200, 599) ? code : 400
  else
    404
  end
end

def logged_body(event)
  body = event["body"].to_s
  body = Base64.decode64(body) if event["isBase64Encoded"]

  truncated = body.bytesize > MAX_LOGGED_BODY_BYTES
  body = body.byteslice(0, MAX_LOGGED_BODY_BYTES) if truncated

  [body.dup.force_encoding(Encoding::UTF_8).scrub, truncated]
end

def status_text(status)
  case status
  when 200 then "OK"
  when 400 then "Bad Request"
  when 404 then "Not Found"
  else "Status"
  end
end
