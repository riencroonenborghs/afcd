# frozen_string_literal: true

class ApplicationTool < ActionTool::Base
  # fast-mcp turns any exception raised by a tool into an error result that
  # contains the full backtrace, which exposes server paths and gem versions
  # to the client and fills the model's context with noise. Catch unexpected
  # errors here, log them in full on the server, and return a short MCP error
  # result with a reference the log line can be found by.
  #
  # InvalidArgumentsError is left to fast-mcp: it reports only the schema
  # validation message, which is what the client needs to correct the call.
  #
  # Arguments are normalised before validation:
  # - null values are dropped, so an optional argument sent as null gets the
  #   tool's default, as if it had been left out. Clients commonly send null
  #   for "not set", and the schemas declare optional arguments as nullable.
  # - unknown arguments are rejected with the list of allowed ones. fast-mcp
  #   would pass them on to #call, which raises ArgumentError; ignoring them
  #   silently would hide a misnamed argument (e.g. max_results for limit).
  def call_with_schema_validation!(**args)
    args = args.compact
    reject_unknown_arguments!(args)

    super(**args)
  rescue FastMcp::Tool::InvalidArgumentsError
    raise
  rescue StandardError => e
    reference = SecureRandom.hex(4)
    Rails.logger.error(
      "[#{self.class.tool_name}] error #{reference}: #{e.class}: #{e.message}\n" \
      "#{Array(e.backtrace).join("\n")}"
    )

    [ error_result(reference), _meta ]
  end

  private

  def reject_unknown_arguments!(args)
    allowed = self.class.input_schema.key_map.map { |key| key.name.to_sym }
    unknown = args.keys - allowed
    return if unknown.empty?

    message = "is not an argument of #{self.class.tool_name} (allowed: #{allowed.join(', ')})"
    raise FastMcp::Tool::InvalidArgumentsError, unknown.to_h { |key| [ key, [ message ] ] }.to_json
  end

  def error_result(reference)
    {
      content: [ {
        type: "text",
        text: "Error: #{self.class.tool_name} failed unexpectedly (reference #{reference}). " \
              "Retry with simpler input; if it keeps failing, report the reference."
      } ],
      isError: true
    }
  end
end
