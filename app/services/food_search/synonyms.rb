# frozen_string_literal: true

class FoodSearch
  # Expands query words into FTS5 expressions that also match the words AFCD
  # uses for the same thing (config/food_synonyms.yml).
  #
  # Every word becomes a quoted prefix term, so punctuation and FTS5 keywords
  # (AND, OR, NOT, NEAR) in user input are matched as plain text. A word or
  # phrase with synonyms becomes a group of alternatives:
  #
  #   expand(%w[ground beef raw])
  #   # => ['(("ground"* AND "beef"*) OR ("beef"* AND "mince"*))', '("raw"*)']
  class Synonyms
    PATH = Rails.root.join("config/food_synonyms.yml")

    def self.default
      @default ||= load(PATH)
    end

    def self.load(path)
      new(YAML.safe_load_file(path) || {})
    end

    # table: { "ground beef" => ["beef mince"], ... }
    def initialize(table)
      @table = table.to_h do |term, alternatives|
        [ words_in(term), Array(alternatives).map { |alternative| words_in(alternative) } ]
      end
      @longest_term = @table.keys.map(&:size).max || 0
    end

    # Returns one FTS5 expression per word or matched phrase. Join them with
    # AND to require all, or OR to require any.
    def expand(words)
      groups = []
      position = 0

      while position < words.size
        term, alternatives = longest_match(words, position)
        groups << group_expression([ term, *alternatives ])
        position += term.size
      end

      groups
    end

    private

    # Same tokenisation as the query, so entries can't inject FTS5 syntax.
    def words_in(text)
      text.to_s.downcase.scan(/[[:alnum:]]+/)
    end

    def longest_match(words, position)
      @longest_term.downto(2) do |length|
        term = words[position, length]
        return [ term, @table[term] ] if term.size == length && @table.key?(term)
      end

      term = [ words[position] ]
      [ term, @table.fetch(term, []) ]
    end

    def group_expression(phrases)
      alternatives = phrases.uniq.map { |phrase| "(#{phrase.map { |word| %("#{word}"*) }.join(' AND ')})" }
      alternatives.size == 1 ? alternatives.first : "(#{alternatives.join(' OR ')})"
    end
  end
end
