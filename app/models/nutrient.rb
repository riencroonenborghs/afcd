# frozen_string_literal: true

# The nutrient columns of the foods table, with label, unit and group, read
# from config/nutrients.yml, plus kcal values computed from the kJ columns.
#
# All values are per 100 g of edible portion. Units differ between nutrients
# (g, mg, µg, kJ), and two kinds of column are not amounts at all: fatty acids
# in "% of total fatty acids" and amino acids in "mg/g nitrogen". Tools report
# every value with its unit so callers never have to guess.
class Nutrient
  Definition = Data.define(:column, :label, :unit, :group, :source_header, :note, :derived_from) do
    def stored? = derived_from.nil?

    # Only amounts per 100 g can be scaled to a portion and added up.
    def amount? = !NOT_AMOUNTS.include?(unit)

    def value_for(food)
      return food[column] if stored?

      kilojoules = food[derived_from]
      kilojoules * KCAL_PER_KJ if kilojoules
    end

    def to_h
      { column:, label:, unit:, group:, note: }.compact
    end
  end

  class UnknownSelection < StandardError; end

  PATH = Rails.root.join("config/nutrients.yml")
  KCAL_PER_KJ = 0.239006
  NOT_AMOUNTS = [ "% of total fatty acids", "mg/g nitrogen" ].freeze

  DERIVED = [
    Definition.new(column: "energy_with_dietary_fibre_equated_kcal", label: "Energy with dietary fibre, equated",
                   unit: "kcal", group: "energy", source_header: nil, derived_from: "energy_with_dietary_fibre_equated",
                   note: "Computed from kJ (1 kJ = 0.239 kcal)."),
    Definition.new(column: "energy_without_dietary_fibre_equated_kcal", label: "Energy, without dietary fibre, equated",
                   unit: "kcal", group: "energy", source_header: nil, derived_from: "energy_without_dietary_fibre_equated",
                   note: "Computed from kJ (1 kJ = 0.239 kcal).")
  ].freeze

  # Nutrition-label panel, returned when no nutrients are requested.
  DEFAULT_PANEL = %w[
    energy_with_dietary_fibre_equated energy_with_dietary_fibre_equated_kcal
    protein fat_total total_saturated_fatty_acids_equated_g
    available_carbohydrate_without_sugar_alcohols total_sugars total_dietary_fibre sodium_na
  ].freeze

  # A resolved nutrients: argument. include_missing is true when the caller
  # named nutrients one by one (or got the default panel): those are reported
  # with value null when not analysed. Groups and "all" only report analysed
  # values, as listing every missing fatty acid would swamp the response.
  Selection = Data.define(:definitions, :include_missing)

  class << self
    def all
      @all ||= begin
        stored = YAML.safe_load_file(PATH).map do |column, attributes|
          attributes = attributes.symbolize_keys.slice(:label, :unit, :group, :source_header, :note)
          Definition.new(**{ column:, derived_from: nil, note: nil }.merge(attributes))
        end
        (stored + DERIVED).freeze
      end
    end

    def stored
      all.select(&:stored?)
    end

    def find(column)
      index[column.to_s]
    end

    def groups
      all.map(&:group).uniq
    end

    # selectors: nil (default panel), or column names, group names and "all".
    def select(selectors)
      return Selection.new(definitions: DEFAULT_PANEL.map { |column| find(column) }, include_missing: true) if selectors.blank?

      selectors = selectors.map(&:to_s)
      unknown = selectors - index.keys - groups - [ "all" ]
      raise UnknownSelection, unknown_message(unknown) if unknown.any?

      definitions = selectors.flat_map do |selector|
        if selector == "all" then all
        elsif groups.include?(selector) then all.select { |definition| definition.group == selector }
        else [ find(selector) ]
        end
      end

      Selection.new(definitions: definitions.uniq, include_missing: selectors.none? { |s| s == "all" || groups.include?(s) })
    end

    private

    def index
      @index ||= all.index_by(&:column)
    end

    def unknown_message(unknown)
      "Unknown nutrient or group: #{unknown.join(', ')}. Use column names from list_afcd_nutrients, " \
        "or a group: #{groups.join(', ')}, or \"all\"."
    end
  end
end
