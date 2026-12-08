# frozen_string_literal: true

require "rails_helper"

RSpec.describe FoodTool do
  subject(:tool) { described_class.new }

  let!(:apple_fuji) { create(:food, :apple_fuji) }
  let!(:apple_golden_delicious) { create(:food, :apple_golden_delicious) }
  let!(:cider_apple) { create(:food, :cider_apple) }
  let!(:juice_apple) { create(:food, :juice_apple) }
  let!(:beef_mince) { create(:food, :beef_mince) }

  let(:identity_keys) { %w[public_food_key food_name classification derivation nutrients] }
  let(:apple_keys) { %w[F000091 F000092 F002955 F004663] }

  # Goes through call_with_schema_validation!, the entry point fast-mcp uses,
  # so argument normalisation and error handling in ApplicationTool apply.
  # Successful results arrive as JSON text, as the client sees them; the
  # payload is parsed with symbol keys at the top level (:total_matches, :returned, :results)
  # and string keys in each row. Error results are returned as they are.
  def search(**args)
    result, _meta = tool.call_with_schema_validation!(**args)
    return result if result[:isError]

    JSON.parse(result[:content].sole[:text]).transform_keys(&:to_sym)
  end

  def empty_response
    { dataset: Food::DATASET, basis: Food::BASIS, match: "none", total_matches: 0, returned: 0, results: [],
      hint: FoodTool::NO_MATCH_HINT }
  end

  def keys_of(response)
    response[:results].map { |row| row["public_food_key"] }
  end

  describe "MCP contract" do
    it "is exposed under the documented tool name" do
      expect(described_class.tool_name).to eq("query_afcd_food_database")
    end

    it "is annotated as read-only and closed-world" do
      expect(described_class.annotations).to include(read_only_hint: true, open_world_hint: false)
    end

    it "requires query and allows nutrients, limit and verbose" do
      schema = described_class.input_schema_to_json

      expect(schema[:required]).to eq([ "query" ])
      expect(schema[:properties].keys).to contain_exactly(:query, :nutrients, :limit, :verbose)
    end

    it "rejects an empty query during schema validation" do
      expect { tool.call_with_schema_validation!(query: "") }
        .to raise_error(FastMcp::Tool::InvalidArgumentsError)
    end
  end

  describe "search" do
    it "finds every food whose name contains the word" do
      response = search(query: "apple")

      expect(response[:returned]).to eq(4)
      expect(keys_of(response)).to match_array(apple_keys)
    end

    it "matches word prefixes" do
      expect(keys_of(search(query: "app"))).to match_array(apple_keys)
    end

    it "requires every word to match" do
      expect(keys_of(search(query: "apple raw"))).to contain_exactly("F000091", "F000092")
    end

    it "is case-insensitive" do
      expect(keys_of(search(query: "BEEF Mince"))).to eq(keys_of(search(query: "beef mince")))
    end

    it "falls back to fuzzy matching when full-text search finds nothing" do
      # "ppl" is not a word prefix, so only the fuzzy stage can match it.
      response = search(query: "ppl")

      expect(response[:match]).to eq("fuzzy")
      expect(keys_of(response)).to match_array(apple_keys)
    end

    it "returns an empty result with a hint when nothing matches" do
      expect(search(query: "zzzz")).to eq(empty_response)
    end

    it "finds foods added after the index was built" do
      quandong = create(:food, food_name: "Quandong, raw")

      expect(keys_of(search(query: "quandong"))).to eq([ quandong.public_food_key ])
    end

    it "stops finding a food under its old name after a rename" do
      beef_mince.update!(food_name: "Lamb, mince, raw")

      expect(keys_of(search(query: "beef"))).to be_empty
      expect(keys_of(search(query: "lamb"))).to eq([ "F000666" ])
    end

    it "stops finding a food after it is deleted" do
      beef_mince.destroy!

      expect(keys_of(search(query: "beef"))).to be_empty
    end
  end

  describe "ranking" do
    # Created with the lowest primary key, so it would come first if results
    # were returned in table order. Its name is short, so it would also come
    # first under plain bm25, which favours short documents; only the head
    # noun weight puts the apples above it.
    def create_decoy(food_name)
      create(:food, id: Food.minimum(:id) - 1, food_name: food_name)
    end

    it "ranks foods named after the word above foods that only mention it" do
      create_decoy("Juice, apple, cloudy")

      expect(search(query: "apple")[:results].first(2).pluck("food_name")).to all(start_with("Apple,"))
    end

    it "ranks shorter names first among foods with the same head noun" do
      decoy = create_decoy("Apple, granny smith, peeled, raw, organic, imported")

      expect(keys_of(search(query: "apple")).first(3)).to eq([ "F000091", "F000092", decoy.public_food_key ])
    end

    it "keeps the best matches when the limit cuts the results" do
      create_decoy("Juice, apple, cloudy")

      expect(keys_of(search(query: "apple", limit: 2))).to eq(%w[F000091 F000092])
    end

    it "orders equally close fuzzy matches by head noun, then shorter name" do
      expect(keys_of(search(query: "ppl"))).to eq(%w[F000091 F000092 F002955 F004663])
    end
  end

  describe "punctuation and FTS5 syntax in the query" do
    it "matches AFCD-style names with commas" do
      expect(keys_of(search(query: "Apple, fuji"))).to eq([ "F000091" ])
    end

    it "matches a full food name copied from a previous result" do
      expect(keys_of(search(query: "Cider, apple (alcohol ~4-5% v/v)"))).to eq([ "F002955" ])
    end

    it "splits hyphenated words like the index does" do
      expect(keys_of(search(query: "lower-fat beef"))).to eq([ "F000666" ])
    end

    it "folds diacritics like the index does" do
      expect(keys_of(search(query: "cidér"))).to eq([ "F002955" ])
    end

    [
      "low-fat milk", "bread -white", "100% juice", 'milk "full', "banana:",
      "chicken OR", "NEAR", "apple AND NOT", "(apple)", "apple*", "^apple", "{food_name}: apple"
    ].each do |query|
      it "searches without an error for #{query.inspect}" do
        result = search(query: query)

        expect(result).not_to have_key(:isError)
        expect(result).to include(:total_matches, :returned, :results)
      end
    end

    it "treats FTS5 keywords as ordinary words" do
      # As an FTS5 operator, OR would match apples and beef in the all_words
      # stage. As a word, "or" is in no name, so only the any_word stage matches.
      expect(search(query: "apple OR beef")[:match]).to eq("any_word")
    end

    it "returns an empty result with a hint when the query has no words" do
      expect(search(query: "!!! %%")).to eq(empty_response)
    end
  end

  describe "arguments sent as null" do
    it "uses the default limit when limit is null" do
      create_list(:food, 11, food_name: "Bulk food")

      expect(search(query: "bulk", limit: nil)[:returned]).to eq(10)
    end

    it "returns the default panel when verbose is null" do
      row = search(query: "fuji", verbose: nil)[:results].sole

      expect(row["nutrients"].keys).to eq(Nutrient::DEFAULT_PANEL)
    end

    it "returns the default panel when nutrients is null" do
      row = search(query: "fuji", nutrients: nil)[:results].sole

      expect(row["nutrients"].keys).to eq(Nutrient::DEFAULT_PANEL)
    end
  end

  describe "unknown arguments" do
    it "rejects them and lists the allowed arguments" do
      expect { search(query: "apple", max_results: 50) }
        .to raise_error(FastMcp::Tool::InvalidArgumentsError) { |error|
          expect(JSON.parse(error.message)).to eq(
            "max_results" => [ "is not an argument of query_afcd_food_database (allowed: query, nutrients, limit, verbose)" ]
          )
        }
    end
  end

  describe "limit" do
    it "limits the number of rows returned" do
      expect(search(query: "apple", limit: 2)[:returned]).to eq(2)
    end

    it "limits the substring fallback too" do
      expect(search(query: "ppl", limit: 2)[:returned]).to eq(2)
    end

    it "raises a limit below 1 to 1" do
      expect(search(query: "apple", limit: 0)[:returned]).to eq(1)
      expect(search(query: "apple", limit: -5)[:returned]).to eq(1)
    end

    it "caps the limit at 50" do
      create_list(:food, 51, food_name: "Bulk food")

      expect(search(query: "bulk", limit: 500)[:returned]).to eq(50)
    end

    it "defaults to 10 rows" do
      create_list(:food, 11, food_name: "Bulk food")

      expect(search(query: "bulk")[:returned]).to eq(10)
    end
  end

  describe "total_matches" do
    it "equals returned when every match fits within the limit" do
      expect(search(query: "apple")).to include(total_matches: 4, returned: 4)
    end

    it "counts every match when the limit cuts the results" do
      expect(search(query: "apple", limit: 2)).to include(total_matches: 4, returned: 2)
    end

    it "counts every substring fallback match when the limit cuts the results" do
      expect(search(query: "ppl", limit: 1)).to include(total_matches: 4, returned: 1)
    end

    it "is zero when nothing matches" do
      expect(search(query: "zzzz")).to include(total_matches: 0, returned: 0)
    end

    it "counts beyond the maximum limit" do
      create_list(:food, 60, food_name: "Bulk food")

      expect(search(query: "bulk", limit: 50)).to include(total_matches: 60, returned: 50)
    end
  end

  describe "match" do
    it "is all_words when every word matched" do
      expect(search(query: "apple raw")[:match]).to eq("all_words")
    end

    it "has no hint when something matched" do
      expect(search(query: "apple")).not_to have_key(:hint)
    end
  end

  describe "output" do
    def nutrients_of(**args)
      search(query: "fuji", **args)[:results].sole["nutrients"]
    end

    it "states the dataset and the basis of the values" do
      expect(search(query: "fuji")).to include(dataset: Food::DATASET, basis: "per 100 g edible portion")
    end

    it "returns the identity fields and the default nutrient panel" do
      row = search(query: "fuji")[:results].sole

      expect(row.keys).to match_array(identity_keys)
      expect(row).to include("food_name" => "Apple, fuji, unpeeled, raw", "derivation" => "Analysed")
      expect(row["nutrients"].keys).to eq(Nutrient::DEFAULT_PANEL)
    end

    it "returns each nutrient as a JSON number with its unit" do
      expect(nutrients_of).to include(
        "energy_with_dietary_fibre_equated" => { "value" => 245, "unit" => "kJ" },
        "protein" => { "value" => 0.3, "unit" => "g" },
        "sodium_na" => { "value" => 2.0, "unit" => "mg" }
      )
    end

    it "reports a default panel nutrient that was not analysed as null" do
      expect(nutrients_of["total_saturated_fatty_acids_equated_g"]).to eq("value" => nil, "unit" => "g")
    end

    it "converts kilojoules to kilocalories rounded to one decimal" do
      expect(nutrients_of["energy_with_dietary_fibre_equated_kcal"]).to eq("value" => 58.6, "unit" => "kcal")
    end

    context "with nutrients named" do
      it "returns only those, in the order given" do
        expect(nutrients_of(nutrients: %w[vitamin_c protein]).keys).to eq(%w[vitamin_c protein])
      end

      it "reports a named nutrient that was not analysed as null" do
        expect(nutrients_of(nutrients: %w[iron_fe])).to eq("iron_fe" => { "value" => nil, "unit" => "mg" })
      end
    end

    context "with a group" do
      it "returns the analysed nutrients of the group only" do
        expect(nutrients_of(nutrients: %w[minerals])).to eq("sodium_na" => { "value" => 2.0, "unit" => "mg" })
      end
    end

    context "with an unknown nutrient" do
      it "returns a tool error naming it" do
        result = search(query: "fuji", nutrients: %w[sodium])

        expect(result[:isError]).to be(true)
        expect(result[:content].sole[:text]).to start_with("Error: Unknown nutrient or group: sodium.")
      end
    end

    context "when verbose" do
      it "returns every analysed nutrient and both kcal values" do
        nutrients = nutrients_of(verbose: true)

        expect(nutrients).to include(
          "total_sugars" => { "value" => 12.1, "unit" => "g" },
          "vitamin_c" => { "value" => 5.0, "unit" => "mg" },
          "energy_without_dietary_fibre_equated_kcal" => { "value" => 54.0, "unit" => "kcal" }
        )
        expect(nutrients.values.map { |nutrient| nutrient["value"] }).to all(be_a(Numeric))
      end

      it "omits nutrients that were not analysed" do
        nutrients = search(query: "beef", verbose: true)[:results].sole["nutrients"]

        expect(nutrients.keys).not_to include("vitamin_c", "energy_without_dietary_fibre_equated_kcal")
      end

      it "is overridden by nutrients" do
        expect(nutrients_of(verbose: true, nutrients: %w[protein]).keys).to eq(%w[protein])
      end
    end
  end
end
