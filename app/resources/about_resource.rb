# frozen_string_literal: true

class AboutResource < ApplicationResource
  uri "afcd://about"
  resource_name "About the AFCD data"
  description "What the data is, how to read the values and how to use the tools"
  mime_type "text/markdown"

  def content
    <<~MARKDOWN
      # #{Food::DATASET}

      Nutrient composition of #{Food.count} Australian foods, published by Food Standards Australia
      New Zealand. Composition data only: not dietary advice or intake targets.

      ## Reading the values

      - Every value is #{Food::BASIS}, liquids included (per 100 g, not per 100 mL).
      - Every value comes with its unit. Units differ: most minerals and vitamins are in mg, but
        several are in µg (vitamins A, B12, D, folate, iodine, selenium and more).
      - `null` means AFCD did not analyse the nutrient for that food. It is not zero: don't count it
        as 0 in totals.
      - Fatty acids ending in `_t` are % of total fatty acids, and amino acids ending in `_mg_gn` are
        mg per g of nitrogen. Neither is an amount per 100 g; don't add them to grams.
      - `energy_with_dietary_fibre_equated` (kJ, with a computed kcal value) and
        `available_carbohydrate_without_sugar_alcohols` are the values used on Australian food labels.
      - `derivation` says where a value comes from: Analysed, Borrowed, Imputed, Recipe and so on.
      - `classification` is a numeric AFCD food-group code.

      ## Using the tools

      1. `query_afcd_food_database`: find foods by name. Names run from general to specific
         ("Apple, fuji, unpeeled, raw"); choose the entry whose qualifiers (raw or cooked, drained,
         with skin) match the food, and say which one you used.
      2. `get_afcd_foods`: more nutrients for foods you found, by `public_food_key`.
      3. `compute_afcd_nutrition`: nutrients for given grams of each food, and totals for a meal or
         recipe. Totals with `complete: false` are lower bounds.
      4. `list_afcd_nutrients`: every nutrient column with its unit and group.

      Cite the `food_name` and `public_food_key` of every entry you report.
    MARKDOWN
  end
end
