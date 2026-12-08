# frozen_string_literal: true

# Rebuilds foods_fts with a separate column for the head noun: the part of
# the food name before the first comma ("Apple" in "Apple, fuji, unpeeled,
# raw"). AFCD names run from general to specific, so a match on the head noun
# is a much stronger signal than a match later in the name, and FoodTool
# weights that column higher when ranking with bm25.
#
# The index stores its own copy of the text (no content=foods), because the
# head noun is not a column of foods. The triggers derive it on every write.
class AddHeadNounToFoodsFts < ActiveRecord::Migration[7.2]
  HEAD_NOUN = <<~SQL.squish
    TRIM(SUBSTR(%<name>s, 1,
      CASE WHEN INSTR(%<name>s, ',') > 0 THEN INSTR(%<name>s, ',') - 1 ELSE LENGTH(%<name>s) END))
  SQL

  def up
    drop_index_and_triggers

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

  def down
    drop_index_and_triggers

    execute <<~SQL
      CREATE VIRTUAL TABLE foods_fts USING fts5(
        food_name,
        content=foods,
        content_rowid=id,
        tokenize='unicode61 remove_diacritics 1'
      );
    SQL

    execute "INSERT INTO foods_fts(rowid, food_name) SELECT id, food_name FROM foods;"

    execute <<~SQL
      CREATE TRIGGER foods_ai AFTER INSERT ON foods BEGIN
        INSERT INTO foods_fts(rowid, food_name) VALUES (new.id, new.food_name);
      END;
    SQL

    execute <<~SQL
      CREATE TRIGGER foods_ad AFTER DELETE ON foods BEGIN
        INSERT INTO foods_fts(foods_fts, rowid, food_name) VALUES ('delete', old.id, old.food_name);
      END;
    SQL

    execute <<~SQL
      CREATE TRIGGER foods_au AFTER UPDATE ON foods BEGIN
        INSERT INTO foods_fts(foods_fts, rowid, food_name) VALUES ('delete', old.id, old.food_name);
        INSERT INTO foods_fts(rowid, food_name) VALUES (new.id, new.food_name);
      END;
    SQL
  end

  private

  def head_noun(name)
    format(HEAD_NOUN, name: name)
  end

  def drop_index_and_triggers
    execute "DROP TRIGGER IF EXISTS foods_au;"
    execute "DROP TRIGGER IF EXISTS foods_ad;"
    execute "DROP TRIGGER IF EXISTS foods_ai;"
    execute "DROP TABLE IF EXISTS foods_fts;"
  end
end
