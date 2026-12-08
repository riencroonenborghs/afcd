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
  def call_with_schema_validation!(**args)
    super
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
