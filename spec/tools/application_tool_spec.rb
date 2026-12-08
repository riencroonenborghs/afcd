# frozen_string_literal: true

require "rails_helper"

RSpec.describe ApplicationTool do
  let(:failing_tool) do
    Class.new(described_class) do
      tool_name "failing_tool"
      description "Raises on every call"
      arguments { required(:input).filled(:string) }

      def call(input:)
        raise ArgumentError, "boom from #{input}"
      end
    end
  end

  let(:working_tool) do
    Class.new(described_class) do
      tool_name "working_tool"
      description "Echoes its arguments"
      arguments do
        required(:input).filled(:string)
        optional(:suffix).maybe(:string)
      end

      def call(input:, suffix: "default")
        { input:, suffix: }
      end
    end
  end

  def error_text(result)
    result[:content].sole[:text]
  end

  def json_payload(result)
    JSON.parse(result[:content].sole[:text])
  end

  describe "#call_with_schema_validation!" do
    it "returns an MCP error result when the tool raises" do
      result, _meta = failing_tool.new.call_with_schema_validation!(input: "x")

      expect(result[:isError]).to be(true)
      expect(error_text(result)).to match(/\AError: failing_tool failed unexpectedly \(reference \h{8}\)\./)
    end

    it "keeps the exception message and backtrace out of the result" do
      result, _meta = failing_tool.new.call_with_schema_validation!(input: "x")

      expect(error_text(result)).not_to include("boom", "ArgumentError", ".rb:", Rails.root.to_s)
    end

    it "logs the exception with its backtrace under the same reference" do
      logged = []
      allow(Rails.logger).to receive(:error) { |message| logged << message }

      result, _meta = failing_tool.new.call_with_schema_validation!(input: "x")
      reference = error_text(result)[/reference (\h{8})/, 1]

      expect(logged.sole).to include(
        "[failing_tool] error #{reference}", "ArgumentError: boom from x", "application_tool_spec.rb:"
      )
    end

    it "still raises schema validation errors for fast-mcp to report" do
      expect { failing_tool.new.call_with_schema_validation!(input: "") }
        .to raise_error(FastMcp::Tool::InvalidArgumentsError)
    end

    it "sends a hash result as JSON text" do
      result, _meta = working_tool.new.call_with_schema_validation!(input: "x", suffix: "y")

      expect(result).to eq(content: [ { type: "text", text: '{"input":"x","suffix":"y"}' } ], isError: false)
    end

    it "applies the default for an optional argument sent as null" do
      result, _meta = working_tool.new.call_with_schema_validation!(input: "x", suffix: nil)

      expect(json_payload(result)).to eq("input" => "x", "suffix" => "default")
    end

    it "still rejects a required argument sent as null" do
      expect { working_tool.new.call_with_schema_validation!(input: nil) }
        .to raise_error(FastMcp::Tool::InvalidArgumentsError, /input/)
    end

    it "rejects unknown arguments and lists the allowed ones" do
      expect { working_tool.new.call_with_schema_validation!(input: "x", sufix: "y", extra: 1) }
        .to raise_error(FastMcp::Tool::InvalidArgumentsError) { |error|
          message = "is not an argument of working_tool (allowed: input, suffix)"
          expect(JSON.parse(error.message)).to eq("sufix" => [ message ], "extra" => [ message ])
        }
    end
  end

  describe "result format" do
    def tool_returning(value)
      Class.new(described_class) do
        tool_name "returning_tool"
        description "Returns a fixed value"
        define_method(:call) { value }
      end
    end

    def result_of(value)
      result, _meta = tool_returning(value).new.call_with_schema_validation!
      result
    end

    it "sends an array result as JSON text" do
      expect(json_payload(result_of([ 1, "two" ]))).to eq([ 1, "two" ])
    end

    it "sends decimals as JSON numbers, not inspect output" do
      text = result_of({ value: 12.1 })[:content].sole[:text]

      expect(text).to eq('{"value":12.1}')
    end

    it "passes a result already in MCP shape through unchanged" do
      mcp = { content: [ { type: "text", text: "hello" } ], isError: false }

      expect(result_of(mcp)).to eq(mcp)
    end

    it "passes a string result through for fast-mcp to wrap" do
      expect(result_of("hello")).to eq("hello")
    end
  end

  describe "a tools/call request through the MCP server" do
    let(:transport) do
      Class.new do
        attr_reader :messages

        def initialize
          @messages = []
        end

        def send_message(message)
          @messages << message
        end
      end.new
    end

    let(:server) do
      FastMcp::Server.new(name: "test", version: "0.0.0", logger: Logger.new(File::NULL))
        .tap { |s| s.transport = transport }
    end

    def call_tool(name, arguments)
      server.handle_request(
        JSON.generate(jsonrpc: "2.0", id: 1, method: "tools/call", params: { name:, arguments: })
      )
      transport.messages.sole.deep_symbolize_keys
    end

    before { server.register_tool(failing_tool) }

    it "sends the client a short error result with no backtrace" do
      response = call_tool("failing_tool", { input: "x" })

      expect(response[:result][:isError]).to be(true)
      expect(error_text(response[:result])).to start_with("Error: failing_tool failed unexpectedly")
      expect(response.to_json).not_to include("boom", ".rb:", Rails.root.to_s)
    end

    it "still reports invalid arguments with the validation message" do
      response = call_tool("failing_tool", { input: "" })

      expect(response[:result][:isError]).to be(true)
      expect(error_text(response[:result])).to include("input", "must be filled")
    end

    it "sends a successful result to the client as JSON text" do
      server.register_tool(working_tool)
      response = call_tool("working_tool", { input: "x" })

      expect(response[:result]).to eq(content: [ { type: "text", text: '{"input":"x","suffix":"default"}' } ],
                                      isError: false)
    end

    it "reports unknown arguments without a backtrace" do
      response = call_tool("failing_tool", { input: "x", max_results: 50 })

      expect(response[:result][:isError]).to be(true)
      expect(error_text(response[:result])).to include("max_results", "is not an argument of failing_tool")
      expect(response.to_json).not_to include(".rb:", Rails.root.to_s)
    end
  end

  describe "FoodTool" do
    it "returns a clean error when the database fails" do
      allow(ActiveRecord::Base.connection).to receive(:select_values)
        .and_raise(ActiveRecord::StatementInvalid, "SQLite3::SQLException: no such table: foods_fts")

      result, _meta = FoodTool.new.call_with_schema_validation!(query: "apple")

      expect(result[:isError]).to be(true)
      expect(error_text(result)).to start_with("Error: query_afcd_food_database failed unexpectedly")
      expect(error_text(result)).not_to include("foods_fts", "SQLite")
    end
  end
end
