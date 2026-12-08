# frozen_string_literal: true

require "rails_helper"

RSpec.describe ListNutrientsTool do
  def list(**args)
    result, _meta = described_class.new.call_with_schema_validation!(**args)
    return result if result[:isError]

    JSON.parse(result[:content].sole[:text])
  end

  it "lists every nutrient with its unit and group" do
    response = list

    expect(response["nutrients"].size).to eq(Nutrient.all.size)
    expect(response["nutrients"]).to include(
      a_hash_including("column" => "cobalamin_b12", "unit" => "µg", "group" => "vitamins")
    )
    expect(response).to include("groups" => Nutrient.groups, "default_panel" => Nutrient::DEFAULT_PANEL)
  end

  it "filters by group" do
    expect(list(group: "minerals")["nutrients"].map { |n| n["group"] }.uniq).to eq(%w[minerals])
  end

  it "returns an error for an unknown group" do
    result = list(group: "metals")

    expect(result[:isError]).to be(true)
    expect(result[:content].sole[:text]).to start_with("Error: Unknown group: metals.")
  end
end
