# frozen_string_literal: true

# FTS5 creates its shadow tables (<name>_data, _idx, _content, _docsize,
# _config) itself when CREATE VIRTUAL TABLE runs. sqlite3's .schema dumps
# them as well, which makes loading db/structure.sql report "table already
# exists". sqlite_sequence is SQLite-internal and cannot be created explicitly
# either. Strip them from the dump after it is written.
Rake::Task["db:schema:dump"].enhance do
  path = Rails.root.join("db/structure.sql")
  next unless File.exist?(path)

  sql = File.read(path)
  fts_tables = sql.scan(/^CREATE VIRTUAL TABLE (\w+) USING fts5\(/).flatten
  stripped = fts_tables.reduce(sql) do |dump, table|
    dump.gsub(/^CREATE TABLE '#{table}_(?:data|idx|content|docsize|config)'\([^\n]*\n/, "")
  end
  stripped = stripped.gsub(/^CREATE TABLE sqlite_sequence\([^\n]*\n/, "")

  File.write(path, stripped) unless stripped == sql
end
