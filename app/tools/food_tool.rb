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
    required(:query).filled(:string).description("Food name, partial name or fuzzy search")
    optional(:verbose).maybe(:bool).description("Verbose output")
    optional(:limit).maybe(:integer).description("Max. rows to return (default 10, max 50)")
  end

  def call(query:, verbose: false, limit: 10)
    limit = [limit.to_i.clamp(1, 50), 50].min

    fts_query = fts_query_for(query)
    return { count: 0, results: [] } if fts_query.nil?

    matched_ids = ActiveRecord::Base.connection.select_values(
      "SELECT rowid FROM foods_fts WHERE foods_fts MATCH #{ActiveRecord::Base.connection.quote(fts_query)} LIMIT #{limit}"
    )

    scope = if matched_ids.any?
      Food.where(id: matched_ids)
    else
      Food.where("LOWER(food_name) LIKE LOWER(?)", "%#{query}%").limit(limit)
    end

    Rails.logger.info("[FoodTool] query: #{query} - found #{scope.count}")

    results = scope.map { |food| food.as_json(verbose: verbose) }

    { count: results.size, results: results }
  end

  private

  # Builds an FTS5 query that treats the user's input as plain words.
  #
  # Punctuation and the keywords AND, OR, NOT and NEAR are FTS5 query syntax,
  # so passing raw input breaks on ordinary text such as "Apple, raw" or
  # "low-fat milk". Each word is quoted, which makes FTS5 read it as a literal
  # string, and gets a trailing * for prefix matching. Splitting on anything
  # that isn't a letter or digit matches how the unicode61 tokenizer splits
  # the indexed food names.
  #
  # Returns nil when the input contains no words to search for.
  def fts_query_for(query)
    words = query.scan(/[[:alnum:]]+/)
    return if words.empty?

    words.map { |word| %("#{word}"*) }.join(" ")
  end
end
