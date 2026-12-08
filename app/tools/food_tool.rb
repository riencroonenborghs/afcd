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
    limit = limit.to_i.clamp(1, 50)

    fts_query = fts_query_for(query)
    return { total_matches: 0, returned: 0, results: [] } if fts_query.nil?

    foods, total = full_text_search(fts_query, limit)
    foods, total = substring_search(query, limit) if total.zero?

    Rails.logger.info("[FoodTool] query: #{query} - #{total} matches, returned #{foods.size}")

    # total_matches lets the caller see that results were cut off by limit
    # (total_matches > returned) and search again with a higher limit or a
    # more specific query.
    {
      total_matches: total,
      returned: foods.size,
      results: foods.map { |food| food.as_json(verbose: verbose) }
    }
  end

  private

  # bm25 column weights for foods_fts(head_noun, food_name). The head noun is
  # the part of the name before the first comma ("Apple" in "Apple, fuji,
  # unpeeled, raw"); AFCD names run from general to specific, so a match there
  # should outrank the same word later in a name ("Juice, apple, ...").
  HEAD_NOUN_WEIGHT = 5.0
  FOOD_NAME_WEIGHT = 1.0

  # Returns [foods, total_matches], the best matches first. bm25 scores are
  # negative, lower is better.
  def full_text_search(fts_query, limit)
    total = Food.connection.select_value(
      Food.sanitize_sql_array([ "SELECT COUNT(*) FROM foods_fts WHERE foods_fts MATCH ?", fts_query ])
    )
    return [ [], 0 ] if total.zero?

    ids = Food.connection.select_values(Food.sanitize_sql_array([ <<~SQL, fts_query, limit ]))
      SELECT rowid FROM foods_fts
      WHERE foods_fts MATCH ?
      ORDER BY bm25(foods_fts, #{HEAD_NOUN_WEIGHT}, #{FOOD_NAME_WEIGHT})
      LIMIT ?
    SQL

    [ Food.where(id: ids).index_by(&:id).values_at(*ids), total ]
  end

  # Fallback for input full-text search can't match, such as part of a word.
  # Returns [foods, total_matches]. Shorter names first: with fewer qualifiers
  # they are the more general food.
  def substring_search(query, limit)
    matches = Food.where("LOWER(food_name) LIKE LOWER(?)", "%#{query}%")
    foods = matches.order(Arel.sql("LENGTH(food_name), food_name")).limit(limit).to_a

    [ foods, matches.count ]
  end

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
