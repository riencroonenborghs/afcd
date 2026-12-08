# frozen_string_literal: true

# Search quality (doc/audit/02-search-quality.md):
#
# - foods_fts gets the porter stemmer, so "tomatoes" matches "tomato" and
#   "apples" matches "apple".
# - foods_trigram is a new index of three-letter sequences in each food name.
#   FoodSearch uses it as a last resort to find names that share most of their
#   trigrams with the query, which catches typos ("brocoli") and fragments
#   ("ppl"). It replaces the LIKE '%query%' fallback.
#
# Both indexes store their own copy of the text and are kept in sync with
# foods by triggers.
class ImproveFoodSearchIndexes < ActiveRecord::Migration[7.2]
  HEAD_NOUN = <<~SQL.squish
    TRIM(SUBSTR(%<name>s, 1,
      CASE WHEN INSTR(%<name>s, ',') > 0 THEN INSTR(%<name>s, ',') - 1 ELSE LENGTH(%<name>s) END))
  SQL

  def up
    drop_indexes_and_triggers

    execute <<~SQL
      CREATE VIRTUAL TABLE foods_fts USING fts5(
        head_noun,
        food_name,
        tokenize='porter unicode61 remove_diacritics 1'
      );
    SQL

    execute <<~SQL
      CREATE VIRTUAL TABLE foods_trigram USING fts5(
        food_name,
        tokenize='trigram remove_diacritics 1'
      );
    SQL

    execute <<~SQL
      INSERT INTO foods_fts(rowid, head_noun, food_name)
      SELECT id, #{head_noun('food_name')}, food_name FROM foods;
    SQL
    execute "INSERT INTO foods_trigram(rowid, food_name) SELECT id, food_name FROM foods;"

    execute <<~SQL
      CREATE TRIGGER foods_ai AFTER INSERT ON foods BEGIN
        INSERT INTO foods_fts(rowid, head_noun, food_name)
        VALUES (new.id, #{head_noun('new.food_name')}, new.food_name);
        INSERT INTO foods_trigram(rowid, food_name) VALUES (new.id, new.food_name);
      END;
    SQL

    execute <<~SQL
      CREATE TRIGGER foods_ad AFTER DELETE ON foods BEGIN
        DELETE FROM foods_fts WHERE rowid = old.id;
        DELETE FROM foods_trigram WHERE rowid = old.id;
      END;
    SQL

    execute <<~SQL
      CREATE TRIGGER foods_au AFTER UPDATE OF food_name ON foods BEGIN
        DELETE FROM foods_fts WHERE rowid = old.id;
        DELETE FROM foods_trigram WHERE rowid = old.id;
        INSERT INTO foods_fts(rowid, head_noun, food_name)
        VALUES (new.id, #{head_noun('new.food_name')}, new.food_name);
        INSERT INTO foods_trigram(rowid, food_name) VALUES (new.id, new.food_name);
      END;
    SQL
  end

  # Restores the index from 20261208120000_add_head_noun_to_foods_fts.
  def down
    drop_indexes_and_triggers

    execute <<~SQL
      CREATE VIRTUAL TABLE foods_fts USING fts5(
        head_noun,
        food_name,
        tokenize='unicode61 remove_diacritics 1'
      );
    SQL

    execute <<~SQL
      INSERT INTO foods_fts(rowid, head_noun, food_name)
      SELECT id, #{head_noun('food_name')}, food_name FROM foods;
    SQL

    execute <<~SQL
      CREATE TRIGGER foods_ai AFTER INSERT ON foods BEGIN
        INSERT INTO foods_fts(rowid, head_noun, food_name)
        VALUES (new.id, #{head_noun('new.food_name')}, new.food_name);
      END;
    SQL

    execute <<~SQL
      CREATE TRIGGER foods_ad AFTER DELETE ON foods BEGIN
        DELETE FROM foods_fts WHERE rowid = old.id;
      END;
    SQL

    execute <<~SQL
      CREATE TRIGGER foods_au AFTER UPDATE OF food_name ON foods BEGIN
        DELETE FROM foods_fts WHERE rowid = old.id;
        INSERT INTO foods_fts(rowid, head_noun, food_name)
        VALUES (new.id, #{head_noun('new.food_name')}, new.food_name);
      END;
    SQL
  end

  private

  def head_noun(name)
    format(HEAD_NOUN, name: name)
  end

  def drop_indexes_and_triggers
    execute "DROP TRIGGER IF EXISTS foods_au;"
    execute "DROP TRIGGER IF EXISTS foods_ad;"
    execute "DROP TRIGGER IF EXISTS foods_ai;"
    execute "DROP TABLE IF EXISTS foods_trigram;"
    execute "DROP TABLE IF EXISTS foods_fts;"
  end
end
