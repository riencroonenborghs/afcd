# frozen_string_literal: true

class FoodTool < ApplicationTool
  tool_name "query_afcd_food_database"
  description <<~TEXT.squish
    Search the Australian Food Composition Database (AFCD) by food name and return matching foods
    with their nutrients. Values are per 100 g of edible portion (liquids too, not per 100 mL); every
    value comes with its unit. A value of null means AFCD did not analyse that nutrient for the food,
    not zero. AFCD names run from general to specific ("Apple, fuji, unpeeled, raw"): pick the entry
    whose qualifiers (raw/cooked, drained, skin) match the food, and cite its food_name and
    public_food_key. To get other nutrients for a food you found, call get_afcd_foods with its key;
    to total a meal or recipe, call compute_afcd_nutrition.
  TEXT

  annotations(
    title: "Search AFCD foods",
    read_only_hint: true,
    open_world_hint: false,
    idempotent_hint: true
  )

  arguments do
    required(:query).filled(:string).description(
      "Food name or words from it, e.g. \"apple raw\" or \"beef mince\". Matches word stems and " \
      "common US/UK names (yogurt → yoghurt), then falls back to any word, then to typo-tolerant matching"
    )
    optional(:nutrients).array(:string).description(NUTRIENTS_ARGUMENT)
    optional(:limit).maybe(:integer).description("Max. rows to return (default 10, max 50)")
    optional(:verbose).maybe(:bool).description("Deprecated: same as nutrients: [\"all\"]")
  end

  NO_MATCH_HINT = "No AFCD food matched. Try fewer or more general words, the singular form, " \
                  "or Australian naming (e.g. yoghurt, capsicum, biscuit, confectionery)."

  def call(query:, nutrients: nil, limit: 10, verbose: false)
    selection = Nutrient.select(verbose && nutrients.blank? ? [ "all" ] : nutrients)
    limit = limit.to_i.clamp(1, 50)
    search = FoodSearch.new(query).call(limit:)

    Rails.logger.info(
      "[FoodTool] query: #{query} - #{search.total} matches (#{search.match}), returned #{search.foods.size}"
    )

    # match says how close the results are (all_words, any_word, fuzzy, none).
    # total_matches > returned means the limit cut the results off.
    response = {
      dataset: Food::DATASET,
      basis: Food::BASIS,
      match: search.match,
      total_matches: search.total,
      returned: search.foods.size,
      results: search.foods.map { |food| food.to_tool_json(selection) }
    }
    response[:hint] = NO_MATCH_HINT if search.total.zero?
    response
  end
end
