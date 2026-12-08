# frozen_string_literal: true

require "rails_helper"

RSpec.describe Nutrient do
  describe ".all" do
    it "describes every nutrient column of the foods table" do
      columns = Food.column_names - Food::IDENTITY - %w[id created_at updated_at]

      expect(described_class.stored.map(&:column)).to match_array(columns)
    end

    it "gives every nutrient a label, unit and group" do
      expect(described_class.all).to all(have_attributes(label: be_present, unit: be_present, group: be_present))
    end

    it "includes kcal values computed from the kJ columns" do
      kcal = described_class.find("energy_with_dietary_fibre_equated_kcal")

      expect(kcal).to have_attributes(unit: "kcal", group: "energy", stored?: false)
    end
  end

  describe "Definition" do
    let(:food) { build(:food, :apple_fuji) }

    it "reads a stored value from its column" do
      expect(described_class.find("protein").value_for(food)).to eq(0.3)
    end

    it "computes kcal from kJ" do
      expect(described_class.find("energy_with_dietary_fibre_equated_kcal").value_for(food))
        .to be_within(1e-9).of(245 * described_class::KCAL_PER_KJ)
    end

    it "computes nil kcal when kJ was not analysed" do
      food.energy_without_dietary_fibre_equated = nil

      expect(described_class.find("energy_without_dietary_fibre_equated_kcal").value_for(food)).to be_nil
    end

    it "treats percentages of fatty acids and mg/g nitrogen as not amounts" do
      expect(described_class.all.reject(&:amount?).map(&:unit).uniq)
        .to contain_exactly("% of total fatty acids", "mg/g nitrogen")
      expect(described_class.find("protein")).to be_amount
    end
  end

  describe ".select" do
    def columns(selectors)
      described_class.select(selectors).definitions.map(&:column)
    end

    it "returns the default panel, with missing values, when nothing is asked for" do
      [ nil, [] ].each do |selectors|
        selection = described_class.select(selectors)

        expect(selection.definitions.map(&:column)).to eq(described_class::DEFAULT_PANEL)
        expect(selection.include_missing).to be(true)
      end
    end

    it "returns named nutrients in order, with missing values" do
      selection = described_class.select(%w[vitamin_c protein])

      expect(selection.definitions.map(&:column)).to eq(%w[vitamin_c protein])
      expect(selection.include_missing).to be(true)
    end

    it "expands a group, without missing values" do
      selection = described_class.select(%w[minerals])

      expect(selection.definitions).to all(have_attributes(group: "minerals"))
      expect(selection.definitions.size).to eq(17)
      expect(selection.include_missing).to be(false)
    end

    it "returns every nutrient for all" do
      expect(columns(%w[all])).to match_array(described_class.all.map(&:column))
    end

    it "lists a nutrient once when it is asked for twice" do
      expect(columns(%w[sodium_na minerals]).count("sodium_na")).to eq(1)
    end

    it "rejects unknown selectors and names them" do
      expect { described_class.select(%w[sodium protein vitamins_x]) }
        .to raise_error(described_class::UnknownSelection, /\AUnknown nutrient or group: sodium, vitamins_x\./)
    end
  end
end
