# frozen_string_literal: true

# FTS5 creates its shadow tables (foods_fts_data, _idx, _content, _docsize, _config)
# itself when CREATE VIRTUAL TABLE runs. sqlite3's .schema dumps them as well,
# which makes loading db/structure.sql report "table already exists".
# sqlite_sequence is SQLite-internal and cannot be created explicitly either.
# Strip them from the dump after it is written.
Rake::Task["db:schema:dump"].enhance do
  path = Rails.root.join("db/structure.sql")
  next unless File.exist?(path)

  sql = File.read(path)
  stripped = sql
    .gsub(/^CREATE TABLE '\w+_fts_(?:data|idx|content|docsize|config)'\([^\n]*\n/, "")
    .gsub(/^CREATE TABLE sqlite_sequence\([^\n]*\n/, "")
  File.write(path, stripped) unless stripped == sql
end
