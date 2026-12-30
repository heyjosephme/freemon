# frozen_string_literal: true

# Reading a ZIP the app made (YearExport), in tests.
module ZipHelper
  # { "経費.csv" => bytes, "経費/…pdf" => bytes }, names as UTF-8.
  def unzip(bytes)
    entries = {}
    Zip::File.open_buffer(StringIO.new(bytes.b)) do |zip|
      zip.each { |entry| entries[entry.name.dup.force_encoding(Encoding::UTF_8)] = entry.get_input_stream.read }
    end
    entries
  end

  # A CSV entry as rows of hashes; fails unless it starts with the BOM.
  def csv_rows(entries, name)
    text = entries.fetch(name).dup.force_encoding(Encoding::UTF_8)
    assert text.start_with?("\uFEFF"), "#{name} has no BOM"
    CSV.parse(text.delete_prefix("\uFEFF"), headers: true).map(&:to_h)
  end

  # Every path named in a list's ファイル column (a cell holds one per line).
  def listed_files(rows) = rows.flat_map { |row| row["ファイル"].to_s.split("\n") }
end
