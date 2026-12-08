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
      description "Echoes its input"
      arguments { required(:input).filled(:string) }

      def call(input:)
        { echoed: input }
      end
    end
  end

  def error_text(result)
    result[:content].sole[:text]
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

    it "returns successful results unchanged" do
      result, _meta = working_tool.new.call_with_schema_validation!(input: "x")

      expect(result).to eq(echoed: "x")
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
