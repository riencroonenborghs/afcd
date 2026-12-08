# frozen_string_literal: true

require "rails_helper"
require "csv"

RSpec.describe FoodSearch::Synonyms do
  subject(:synonyms) do
    described_class.new(
      "yogurt" => [ "yoghurt" ],
      "ground" => [ "minced" ],
      "ground beef" => [ "beef mince" ]
    )
  end

  describe "#expand" do
    it "turns a word without synonyms into a quoted prefix term" do
      expect(synonyms.expand(%w[raw])).to eq([ '("raw"*)' ])
    end

    it "offers the synonyms as alternatives to the word" do
      expect(synonyms.expand(%w[yogurt])).to eq([ '(("yogurt"*) OR ("yoghurt"*))' ])
    end

    it "matches the longest phrase first" do
      expect(synonyms.expand(%w[ground beef raw])).to eq([
        '(("ground"* AND "beef"*) OR ("beef"* AND "mince"*))',
        '("raw"*)'
      ])
    end

    it "falls back to a shorter phrase when the longer one doesn't follow" do
      expect(synonyms.expand(%w[ground lamb])).to eq([ '(("ground"*) OR ("minced"*))', '("lamb"*)' ])
    end

    it "keeps FTS5 syntax in table entries out of the expression" do
      table = described_class.new("all-purpose flour" => [ 'plain "flour" OR' ])

      expect(table.expand(%w[all purpose flour]))
        .to eq([ '(("all"* AND "purpose"* AND "flour"*) OR ("plain"* AND "flour"* AND "or"*))' ])
    end
  end

  describe "config/food_synonyms.yml" do
    let(:table) { YAML.safe_load_file(described_class::PATH) }

    let(:afcd_words) do
      CSV.foreach(Rails.root.join("db/csv/import.csv"), headers: true)
         .flat_map { |row| row["Food Name"].to_s.downcase.scan(/[[:alnum:]]+/) }
         .to_set
    end

    it "maps lower-case terms to lists of alternatives" do
      expect(table).to all(satisfy { |term, alternatives|
        term == term.downcase && alternatives.is_a?(Array) && alternatives.all?(String)
      })
    end

    it "only lists alternatives whose words occur in AFCD food names" do
      missing = table.values.flatten.flat_map(&:split).reject { |word| afcd_words.include?(word) }

      expect(missing).to be_empty
    end
  end
end
