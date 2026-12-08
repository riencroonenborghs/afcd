# frozen_string_literal: true

require "rails_helper"

RSpec.describe FoodSearch do
  let(:synonyms) do
    FoodSearch::Synonyms.new(
      "yogurt" => [ "yoghurt" ],
      "soda" => [ "soft drink" ],
      "ground beef" => [ "beef mince" ],
      "cooked" => %w[boiled baked]
    )
  end

  def search(query, limit: 10)
    described_class.new(query, synonyms:).call(limit:)
  end

  def names(result)
    result.foods.map(&:food_name)
  end

  def create_foods(*food_names)
    food_names.each { |food_name| create(:food, food_name:) }
  end

  describe "stemming" do
    before { create_foods("Tomato, common, raw", "Apple, fuji, raw", "Biscuit, sweet, plain") }

    # Without stemming the fuzzy stage would still find these, so check that
    # the full-text stage matched them.
    it "matches the plural of a word in the name" do
      expect(search("tomatoes")).to have_attributes(match: "all_words")
      expect(names(search("tomatoes"))).to eq([ "Tomato, common, raw" ])
      expect(names(search("apples"))).to eq([ "Apple, fuji, raw" ])
    end

    it "matches a plural query in a multi-word search" do
      result = search("biscuits plain")

      expect(result).to have_attributes(match: "all_words")
      expect(names(result)).to eq([ "Biscuit, sweet, plain" ])
    end

    it "still matches word prefixes" do
      create_foods("Chicken, breast, raw", "Chickpea, dried")

      expect(names(search("chick"))).to contain_exactly("Chicken, breast, raw", "Chickpea, dried")
    end
  end

  describe "synonyms" do
    it "matches the AFCD word for a US spelling" do
      create_foods("Yoghurt, natural, regular fat")

      expect(search("yogurt")).to have_attributes(match: "all_words")
      expect(names(search("yogurt"))).to eq([ "Yoghurt, natural, regular fat" ])
    end

    it "still matches the word that was searched for" do
      create_foods("Soft drink, cola", "Soda water")

      expect(names(search("soda"))).to contain_exactly("Soft drink, cola", "Soda water")
    end

    it "replaces a multi-word phrase" do
      create_foods("Beef, mince, regular fat, raw", "Beef, rump steak, raw")

      expect(names(search("ground beef"))).to eq([ "Beef, mince, regular fat, raw" ])
    end

    it "matches any of several alternatives, combined with the other words" do
      create_foods("Rice, white, boiled", "Rice, brown, baked", "Rice, white, uncooked", "Potato, boiled")

      expect(names(search("rice cooked"))).to contain_exactly("Rice, white, boiled", "Rice, brown, baked")
    end

    it "uses config/food_synonyms.yml by default" do
      create_foods("Yoghurt, natural, regular fat")

      expect(described_class.new("yogurt").call(limit: 10).foods.map(&:food_name))
        .to eq([ "Yoghurt, natural, regular fat" ])
    end
  end

  describe "stages" do
    before { create_foods("Apple, fuji, raw", "Broccoli, fresh, raw", "Broccolini, fresh, raw", "Banana, raw") }

    it "is all_words when every word matches" do
      expect(search("apple raw").match).to eq("all_words")
    end

    it "falls back to any_word when not every word matches" do
      result = search("apple spaceship")

      expect(result.match).to eq("any_word")
      expect(names(result)).to eq([ "Apple, fuji, raw" ])
    end

    it "skips any_word for a single word" do
      expect(search("spaceship").match).to eq("none")
    end

    it "falls back to fuzzy for typos" do
      expect(search("brocoli")).to have_attributes(match: "fuzzy")
      expect(names(search("bannana"))).to eq([ "Banana, raw" ])
    end

    it "matches part of a word in the fuzzy stage" do
      expect(names(search("ppl"))).to eq([ "Apple, fuji, raw" ])
    end

    it "ranks the closest fuzzy match first" do
      expect(names(search("brocoli"))).to eq([ "Broccoli, fresh, raw", "Broccolini, fresh, raw" ])
    end

    it "requires every word to be close to a word in the same name" do
      # Each typo is close to a different food, so no single name matches both.
      expect(search("brocoli bannana").match).to eq("none")
    end

    it "ignores words shorter than three letters in the fuzzy stage" do
      expect(names(search("brocoli xy"))).to start_with("Broccoli, fresh, raw")
    end

    it "rejects words that share no letters" do
      expect(search("xylophone").match).to eq("none")
    end

    it "rejects words below the closeness threshold" do
      # yogurt and yoghurt share 2 of their 7 distinct trigrams (closeness
      # 0.44), which is why the synonym table maps one to the other.
      create_foods("Yoghurt, natural, regular fat")

      result = described_class.new("yogurt", synonyms: FoodSearch::Synonyms.new({})).call(limit: 10)

      expect(result.match).to eq("none")
    end

    it "folds diacritics in the fuzzy stage" do
      expect(names(search("bànàna"))).to eq([ "Banana, raw" ])
    end

    it "returns none for input with no words" do
      expect(search("!!! %%")).to have_attributes(foods: [], total: 0, match: "none")
    end
  end

  describe "total" do
    before { create_list(:food, 5, food_name: "Broccoli, fresh, raw") }

    it "counts every full-text match, not just those returned" do
      expect(search("broccoli", limit: 2)).to have_attributes(total: 5, match: "all_words")
    end

    it "counts every fuzzy match, not just those returned" do
      expect(search("brocoli", limit: 2)).to have_attributes(total: 5, match: "fuzzy")
    end
  end
end
