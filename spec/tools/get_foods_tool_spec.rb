# frozen_string_literal: true

require "rails_helper"

RSpec.describe GetFoodsTool do
  subject(:tool) { described_class.new }

  before do
    create(:food, :apple_fuji)
    create(:food, :beef_mince)
  end

  def get(**args)
    result, _meta = tool.call_with_schema_validation!(**args)
    return result if result[:isError]

    JSON.parse(result[:content].sole[:text])
  end

  it "is exposed as get_afcd_foods" do
    expect(described_class.tool_name).to eq("get_afcd_foods")
  end

  it "returns the foods in the order of the keys given" do
    response = get(public_food_keys: %w[F000666 F000091])

    expect(response["results"].map { |food| food["public_food_key"] }).to eq(%w[F000666 F000091])
    expect(response).to include("dataset" => Food::DATASET, "basis" => Food::BASIS, "not_found" => [])
  end

  it "accepts keys in any case and with whitespace" do
    expect(get(public_food_keys: [ " f000091 " ])["results"].sole["public_food_key"]).to eq("F000091")
  end

  it "lists keys that do not exist" do
    response = get(public_food_keys: %w[F000091 F999999])

    expect(response["results"].size).to eq(1)
    expect(response["not_found"]).to eq(%w[F999999])
  end

  it "returns the default panel" do
    expect(get(public_food_keys: %w[F000091])["results"].sole["nutrients"].keys).to eq(Nutrient::DEFAULT_PANEL)
  end

  it "returns the nutrients asked for" do
    nutrients = get(public_food_keys: %w[F000091], nutrients: %w[vitamin_c])["results"].sole["nutrients"]

    expect(nutrients).to eq("vitamin_c" => { "value" => 5.0, "unit" => "mg" })
  end

  it "rejects an empty list of keys" do
    expect { tool.call_with_schema_validation!(public_food_keys: []) }
      .to raise_error(FastMcp::Tool::InvalidArgumentsError)
  end

  it "rejects more than 50 keys" do
    expect { tool.call_with_schema_validation!(public_food_keys: Array.new(51) { |i| "F#{i}" }) }
      .to raise_error(FastMcp::Tool::InvalidArgumentsError)
  end
end
