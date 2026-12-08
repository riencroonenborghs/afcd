# frozen_string_literal: true

require "rails_helper"

RSpec.describe ComputeNutritionTool do
  subject(:tool) { described_class.new }

  before do
    create(:food, :apple_fuji)
    create(:food, :beef_mince)
  end

  def compute(**args)
    result, _meta = tool.call_with_schema_validation!(**args)
    return result if result[:isError]

    JSON.parse(result[:content].sole[:text])
  end

  def error_text(result)
    expect(result[:isError]).to be(true)
    result[:content].sole[:text]
  end

  let(:meal) { [ { public_food_key: "F000091", grams: 150 }, { public_food_key: "F000666", grams: 100 } ] }

  it "is exposed as compute_afcd_nutrition" do
    expect(described_class.tool_name).to eq("compute_afcd_nutrition")
  end

  it "scales each item to its grams" do
    item = compute(items: meal, nutrients: %w[protein])["items"].first

    expect(item).to eq("public_food_key" => "F000091", "food_name" => "Apple, fuji, unpeeled, raw", "grams" => 150.0,
                       "nutrients" => { "protein" => { "value" => 0.45, "unit" => "g" } })
  end

  it "adds the scaled values up" do
    totals = compute(items: meal, nutrients: %w[protein sodium_na])["totals"]

    expect(totals).to eq(
      "protein" => { "value" => 23.35, "unit" => "g", "complete" => true },
      "sodium_na" => { "value" => 71.0, "unit" => "mg", "complete" => true }
    )
  end

  it "scales kcal from unrounded values" do
    total = compute(items: [ { public_food_key: "F000091", grams: 1000 } ],
                    nutrients: %w[energy_with_dietary_fibre_equated_kcal])["totals"].values.sole

    # 2450 kJ = 585.565 kcal; scaling the rounded 58.6 would give 586.
    expect(total["value"]).to eq(585.565)
  end

  it "marks a total incomplete and names the foods without a value" do
    total = compute(items: meal, nutrients: %w[vitamin_c])["totals"]["vitamin_c"]

    expect(total).to eq("value" => 7.5, "unit" => "mg", "complete" => false, "missing_for" => %w[F000666])
  end

  it "reports a named nutrient no item has as null" do
    total = compute(items: meal, nutrients: %w[iron_fe])["totals"]["iron_fe"]

    expect(total).to eq("value" => nil, "unit" => "mg", "complete" => false, "missing_for" => %w[F000091 F000666])
  end

  it "uses the default panel" do
    expect(compute(items: meal)["totals"].keys).to eq(Nutrient::DEFAULT_PANEL)
  end

  it "lists the same nutrients for each item as in the totals" do
    response = compute(items: meal, nutrients: %w[vitamins])

    expect(response["totals"].keys).to eq(%w[vitamin_c])
    expect(response["items"].map { |item| item["nutrients"].keys }).to all(eq(%w[vitamin_c]))
    expect(response["items"].last["nutrients"]["vitamin_c"]["value"]).to be_nil
  end

  it "counts a food listed twice twice" do
    items = [ { public_food_key: "F000091", grams: 100 }, { public_food_key: "f000091", grams: 50 } ]

    expect(compute(items:, nutrients: %w[protein])["totals"]["protein"]["value"]).to eq(0.45)
  end

  it "accepts items with string keys, as JSON clients send them" do
    items = [ { "public_food_key" => "F000091", "grams" => 100 } ]

    expect(compute(items:, nutrients: %w[protein])["totals"]["protein"]["value"]).to eq(0.3)
  end

  it "accepts decimal grams" do
    items = [ { public_food_key: "F000091", grams: 12.5 } ]

    expect(compute(items:, nutrients: %w[protein])["totals"]["protein"]["value"]).to eq(0.038)
  end

  describe "nutrients that are not amounts" do
    it "rejects them when named" do
      expect(error_text(compute(items: meal, nutrients: %w[c18_2w6_t])))
        .to start_with("Error: c18_2w6_t can't be scaled or added up (unit: % of total fatty acids)")
    end

    it "leaves them out of a group and says so" do
      response = compute(items: meal, nutrients: %w[fatty_acids])

      expect(response["excluded"]).to eq([ "nutrients in % of total fatty acids: not amounts, can't be scaled or added up" ])
      expect(response["totals"].keys).to all(satisfy { |column| Nutrient.find(column).amount? })
    end
  end

  it "returns an error naming unknown keys" do
    items = [ { public_food_key: "F000091", grams: 100 }, { public_food_key: "F999999", grams: 100 } ]

    expect(error_text(compute(items:))).to start_with("Error: Unknown public_food_key: F999999.")
  end

  describe "validation" do
    def invalid(items)
      expect { tool.call_with_schema_validation!(items:) }.to raise_error(FastMcp::Tool::InvalidArgumentsError)
    end

    it "rejects an empty list" do
      invalid([])
    end

    it "rejects more than 50 items" do
      invalid(Array.new(51) { { public_food_key: "F000091", grams: 1 } })
    end

    it "rejects zero or negative grams" do
      invalid([ { public_food_key: "F000091", grams: 0 } ])
      invalid([ { public_food_key: "F000091", grams: -5 } ])
    end

    it "rejects an item without grams" do
      invalid([ { public_food_key: "F000091" } ])
    end
  end
end
