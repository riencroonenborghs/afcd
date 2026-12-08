# frozen_string_literal: true

class ListNutrientsTool < ApplicationTool
  tool_name "list_afcd_nutrients"
  description <<~TEXT.squish
    List the nutrients AFCD reports: column name (to pass as nutrients to the other tools), label,
    unit and group, with notes on columns that are easy to misread. Optionally filter by group.
  TEXT

  annotations(
    title: "List AFCD nutrients",
    read_only_hint: true,
    open_world_hint: false,
    idempotent_hint: true
  )

  arguments do
    optional(:group).filled(:string).description("Only this group, e.g. minerals or vitamins")
  end

  def self.catalogue(group: nil)
    nutrients = Nutrient.all
    if group
      raise Error, "Unknown group: #{group}. Groups: #{Nutrient.groups.join(', ')}" unless Nutrient.groups.include?(group)

      nutrients = nutrients.select { |nutrient| nutrient.group == group }
    end

    {
      basis: Food::BASIS,
      groups: Nutrient.groups,
      default_panel: Nutrient::DEFAULT_PANEL,
      nutrients: nutrients.map(&:to_h)
    }
  end

  def call(group: nil)
    self.class.catalogue(group:)
  end
end
