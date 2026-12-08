# frozen_string_literal: true

require "rails_helper"

RSpec.describe Food do
  describe "#as_json" do
    let(:food) { create(:food, :apple_fuji) }

    it "returns decimal nutrients as floats" do
      expect(food.as_json).to include("protein" => 0.3, "total_dietary_fibre" => 2.4)
      expect(food.as_json.values).to all(satisfy { |value| !value.is_a?(BigDecimal) })
    end

    it "returns decimal nutrients as floats in verbose mode" do
      expect(food.as_json(verbose: true)).to include("total_sugars" => 12.1, "sodium_na" => 2.0)
      expect(food.as_json(verbose: true).values).to all(satisfy { |value| !value.is_a?(BigDecimal) })
    end

    it "keeps kilojoules as an integer and adds kilocalories" do
      expect(food.as_json).to include("energy_with_dietary_fibre_equated" => 245,
                                      "energy_with_dietary_fibre_equated_kcal" => 58.6)
    end
  end
end
