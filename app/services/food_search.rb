# frozen_string_literal: true

# Finds AFCD foods by name. Runs the stages below in order and returns the
# first that finds anything, together with which stage that was, so callers
# can tell how close the matches are:
#
#   all_words  every word (or one of its synonyms) is in the name; words match
#              as stems and prefixes ("tomatoes" finds "tomato", "chick" finds
#              "chicken" and "chickpea")
#   any_word   at least one word is in the name; only tried with 2+ words
#   fuzzy      every word is close to a word in the name: a prefix of it, part
#              of it, or sharing most of its three-letter sequences ("brocoli"
#              finds "broccoli", "ppl" finds "apple")
#   none       nothing matched
#
# The full-text stages are ranked by bm25 with matches in the head noun (the
# name before the first comma) weighted higher. Fuzzy matches are ranked by
# how close they are, then by how close the head noun is, then shorter name.
class FoodSearch
  Result = Data.define(:foods, :total, :match)

  HEAD_NOUN_WEIGHT = 5.0
  FOOD_NAME_WEIGHT = 1.0

  # Minimum closeness (0..1) for a query word to count as found in a name in
  # the fuzzy stage. 0.5 accepts one or two typos in a word of 6+ letters and
  # rejects words that only share a syllable.
  FUZZY_THRESHOLD = 0.5
  FUZZY_MIN_WORD_LENGTH = 3

  def initialize(query, synonyms: Synonyms.default)
    @words = query.downcase.scan(/[[:alnum:]]+/)
    @synonyms = synonyms
  end

  def call(limit:)
    return none if @words.empty?

    groups = @synonyms.expand(@words)

    result = full_text_search(groups.join(" AND "), limit, "all_words")
    result = full_text_search(groups.join(" OR "), limit, "any_word") if result.total.zero? && groups.size > 1
    result = fuzzy_search(limit) if result.total.zero?
    result.total.zero? ? none : result
  end

  private

  def none
    Result.new(foods: [], total: 0, match: "none")
  end

  def full_text_search(fts_query, limit, match)
    total = connection.select_value(sql("SELECT COUNT(*) FROM foods_fts WHERE foods_fts MATCH ?", fts_query))
    return Result.new(foods: [], total: 0, match:) if total.zero?

    ids = connection.select_values(sql(<<~SQL, fts_query, limit))
      SELECT rowid FROM foods_fts
      WHERE foods_fts MATCH ?
      ORDER BY bm25(foods_fts, #{HEAD_NOUN_WEIGHT}, #{FOOD_NAME_WEIGHT})
      LIMIT ?
    SQL

    Result.new(foods: foods_in_order(ids), total:, match:)
  end

  # The trigram index narrows the candidates to names sharing at least one
  # three-letter sequence with the query; closeness is scored here.
  def fuzzy_search(limit)
    words = @words.map { |word| fold(word) }.select { |word| word.length >= FUZZY_MIN_WORD_LENGTH }
    return none if words.empty?

    trigram_query = words.flat_map { |word| trigrams(word) }.uniq.map { |trigram| %("#{trigram}") }.join(" OR ")
    candidates = connection.select_rows(
      sql("SELECT rowid, food_name FROM foods_trigram WHERE foods_trigram MATCH ?", trigram_query)
    )

    matches = candidates.filter_map do |id, name|
      score = closeness(words, name)
      [ id, name, score, closeness(words, head_noun(name)) || 0 ] if score
    end
    matches.sort_by! { |_id, name, score, head_score| [ -score, -head_score, name.length, name ] }

    Result.new(foods: foods_in_order(matches.first(limit).map(&:first)), total: matches.size, match: "fuzzy")
  end

  # Average closeness of the query words to the name, or nil if any query
  # word has no word in the name above the threshold.
  def closeness(words, name)
    name_words = fold(name).scan(/[a-z0-9]+/)
    scores = words.map { |word| name_words.map { |name_word| word_closeness(word, name_word) }.max || 0 }
    return if scores.any? { |score| score < FUZZY_THRESHOLD }

    scores.sum / scores.size
  end

  def head_noun(name)
    name.split(",", 2).first
  end

  def word_closeness(word, name_word)
    return 1.0 if name_word.start_with?(word)
    return 0.9 if name_word.include?(word)

    a = trigrams(word)
    b = trigrams(name_word)
    return 0.0 if a.empty? || b.empty?

    2.0 * (a & b).size / (a.size + b.size)
  end

  def trigrams(word)
    word.chars.each_cons(3).map(&:join).uniq
  end

  # Lower-case ASCII letters and digits only, as the trigram index sees them.
  def fold(text)
    ActiveSupport::Inflector.transliterate(text).downcase.gsub(/[^a-z0-9 ]/, " ").squish
  end

  def foods_in_order(ids)
    Food.where(id: ids).index_by(&:id).values_at(*ids)
  end

  def sql(statement, *binds)
    Food.sanitize_sql_array([ statement, *binds ])
  end

  def connection
    Food.connection
  end
end
