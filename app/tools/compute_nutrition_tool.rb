# frozen_string_literal: true

class ComputeNutritionTool < ApplicationTool
  tool_name "compute_afcd_nutrition"
  description <<~TEXT.squish
    Compute nutrients for given amounts of AFCD foods and their total, e.g. for a meal or recipe.
    Pass each ingredient's public_food_key (from query_afcd_food_database) and its edible weight in
    grams; use cooked entries for food weighed after cooking. Returns each item scaled to its weight
    and a total per nutrient. A total with complete: false is a lower bound: AFCD has no value for the
    items in missing_for. Nutrients that are not amounts (% of total fatty acids, mg/g nitrogen)
    can't be scaled or added and are left out.
  TEXT

  annotations(
    title: "Compute nutrition for amounts of AFCD foods",
    read_only_hint: true,
    open_world_hint: false,
    idempotent_hint: true
  )

  MAX_ITEMS = 50
  MAX_GRAMS = 100_000
  DECIMALS = 3

  arguments do
    required(:items).value(:array, min_size?: 1, max_size?: MAX_ITEMS).each(:hash) do
      required(:public_food_key).filled(:string).description("AFCD public food key, e.g. F000091")
      required(:grams).filled(:decimal, gt?: 0, lteq?: MAX_GRAMS).description("Edible weight in grams")
    end.description("Ingredients and their weights (1 to #{MAX_ITEMS})")
    optional(:nutrients).array(:string).description(NUTRIENTS_ARGUMENT)
  end

  def call(items:, nutrients: nil)
    selection = Nutrient.select(nutrients)
    definitions, excluded = amounts_only(selection)
    items = items.map { |item| { key: item[:public_food_key].to_s.strip.upcase, grams: item[:grams].to_f } }
    foods = find_foods(items.map { |item| item[:key] })

    scaled = items.map { |item| scale(foods.fetch(item[:key]), item[:grams], definitions) }
    totals = totals(scaled, definitions, include_missing: selection.include_missing)

    response = {
      dataset: Food::DATASET,
      basis: "values scaled from #{Food::BASIS} to each item's grams",
      items: scaled.map { |item| present_item(item, totals.keys) },
      totals:
    }
    response[:excluded] = excluded if excluded.any?
    response
  end

  private

  def amounts_only(selection)
    named = selection.include_missing
    not_amounts = selection.definitions.reject(&:amount?)

    if named && not_amounts.any?
      raise Error, "#{not_amounts.map(&:column).join(', ')} can't be scaled or added up " \
                   "(unit: #{not_amounts.map(&:unit).uniq.join(', ')}); use get_afcd_foods for per-100 g values"
    end

    excluded = not_amounts.map(&:unit).uniq.map { |unit| "nutrients in #{unit}: not amounts, can't be scaled or added up" }
    [ selection.definitions.select(&:amount?), excluded ]
  end

  def find_foods(keys)
    foods = Food.where(public_food_key: keys.uniq).index_by(&:public_food_key)
    missing = keys.uniq - foods.keys
    raise Error, "Unknown public_food_key: #{missing.join(', ')}. Find keys with query_afcd_food_database." if missing.any?

    foods
  end

  def scale(food, grams, definitions)
    values = definitions.to_h do |definition|
      value = food.nutrient_value(definition, precise: true)
      [ definition, value && value * grams / 100 ]
    end
    { food:, grams:, values: }
  end

  def totals(scaled, definitions, include_missing:)
    definitions.each_with_object({}) do |definition, totals|
      present, missing = scaled.partition { |item| item[:values][definition] }
      next if present.empty? && !include_missing

      total = { "value" => present.any? ? present.sum { |item| item[:values][definition] }.round(DECIMALS) : nil,
                "unit" => definition.unit,
                "complete" => missing.empty? }
      total["missing_for"] = missing.map { |item| item[:food].public_food_key }.uniq if missing.any?
      totals[definition.column] = total
    end
  end

  # Items list the same nutrients as the totals, so columns line up.
  def present_item(item, columns)
    nutrients = item[:values].filter_map do |definition, value|
      next unless columns.include?(definition.column)

      [ definition.column, { "value" => value&.round(DECIMALS), "unit" => definition.unit } ]
    end

    { public_food_key: item[:food].public_food_key, food_name: item[:food].food_name,
      grams: item[:grams], nutrients: nutrients.to_h }
  end
end
