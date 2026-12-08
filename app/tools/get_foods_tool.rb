# frozen_string_literal: true

class GetFoodsTool < ApplicationTool
  tool_name "get_afcd_foods"
  description <<~TEXT.squish
    Get AFCD foods by public_food_key (from query_afcd_food_database), with the nutrients you ask for.
    Use it to fetch more nutrients for a food you already found, or to compare several foods side by
    side. Values are per 100 g of edible portion, each with its unit; null means not analysed, not zero.
    Results are in the order of the keys given; keys that don't exist are listed in not_found.
  TEXT

  annotations(
    title: "Get AFCD foods by key",
    read_only_hint: true,
    open_world_hint: false,
    idempotent_hint: true
  )

  MAX_KEYS = 50

  arguments do
    # value(:array, ...) sizes the array; array(:string, min_size?: ...) would size each string.
    required(:public_food_keys).value(:array, min_size?: 1, max_size?: MAX_KEYS).each(:string)
                               .description("AFCD public food keys, e.g. [\"F000091\"] (1 to #{MAX_KEYS})")
    optional(:nutrients).array(:string).description(NUTRIENTS_ARGUMENT)
  end

  def call(public_food_keys:, nutrients: nil)
    selection = Nutrient.select(nutrients)
    keys = public_food_keys.map { |key| key.to_s.strip.upcase }.uniq
    foods = Food.where(public_food_key: keys).index_by(&:public_food_key)

    {
      dataset: Food::DATASET,
      basis: Food::BASIS,
      results: keys.filter_map { |key| foods[key]&.to_tool_json(selection) },
      not_found: keys - foods.keys
    }
  end
end
