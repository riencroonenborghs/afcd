# frozen_string_literal: true

require "rails_helper"

RSpec.describe "MCP resources" do
  describe NutrientsResource do
    it "serves the nutrient catalogue as JSON" do
      expect(described_class.uri).to eq("afcd://nutrients")
      expect(JSON.parse(described_class.new.content)["nutrients"].size).to eq(Nutrient.all.size)
    end
  end

  describe AboutResource do
    it "explains the basis of the values and the tools" do
      create(:food, :apple_fuji)
      content = described_class.new.content

      expect(described_class.uri).to eq("afcd://about")
      expect(content).to include(Food::BASIS, "1 Australian foods", "compute_afcd_nutrition")
    end
  end
end
