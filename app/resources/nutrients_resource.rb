# frozen_string_literal: true

class NutrientsResource < ApplicationResource
  uri "afcd://nutrients"
  resource_name "AFCD nutrients"
  description "Every nutrient AFCD reports: column name, label, unit, group and notes"
  mime_type "application/json"

  def content
    ListNutrientsTool.catalogue.to_json
  end
end
