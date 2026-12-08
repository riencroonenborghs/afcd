# frozen_string_literal: true

class FoodTool < ApplicationTool
  tool_name "query_afcd_food_database"
  description "Query the AFCD Food Database"

  # Optional: Add annotations to provide hints about the tool's behavior
  # annotations(
  #   title: 'User Greeting',
  #   read_only_hint: true,      # This tool only reads data
  #   open_world_hint: false     # This tool only accesses the local database
  # )
  annotations(
    title: "Query the AFCD Food Database",
    read_only_hint: true,
    open_world_hint: false
  )

  arguments do
    required(:query).filled(:string).description(
      "Food name or words from it, e.g. \"apple raw\" or \"beef mince\". Matches word stems and " \
      "common US/UK names (yogurt → yoghurt), then falls back to any word, then to typo-tolerant matching"
    )
    optional(:verbose).maybe(:bool).description("Verbose output")
    optional(:limit).maybe(:integer).description("Max. rows to return (default 10, max 50)")
  end

  NO_MATCH_HINT = "No AFCD food matched. Try fewer or more general words, the singular form, " \
                  "or Australian naming (e.g. yoghurt, capsicum, biscuit, confectionery)."

  def call(query:, verbose: false, limit: 10)
    limit = limit.to_i.clamp(1, 50)
    search = FoodSearch.new(query).call(limit:)

    Rails.logger.info(
      "[FoodTool] query: #{query} - #{search.total} matches (#{search.match}), returned #{search.foods.size}"
    )

    # match says how close the results are (all_words, any_word, fuzzy, none).
    # total_matches > returned means the limit cut the results off.
    response = {
      match: search.match,
      total_matches: search.total,
      returned: search.foods.size,
      results: search.foods.map { |food| food.as_json(verbose: verbose) }
    }
    response[:hint] = NO_MATCH_HINT if search.total.zero?
    response
  end
end
