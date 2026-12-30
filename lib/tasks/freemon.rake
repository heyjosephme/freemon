# frozen_string_literal: true

# Used by bin/freemon backup / restore, which supply DIR and FROM.
namespace :freemon do
  desc "Snapshot the primary database and stored files into DIR"
  task backup: :environment do
    dir = ENV["DIR"].presence or abort "Usage: bin/rails freemon:backup DIR=path"
    puts "Backed up to #{Freemon::Backup.for_app.create(dir)}"
  end

  desc "Snapshot into DIR only if the database is about to be migrated (bin/freemon runs this before every start)"
  task backup_before_update: :environment do
    dir = ENV["DIR"].presence or abort "Usage: bin/rails freemon:backup_before_update DIR=path"
    if Freemon::Backup.update_pending?
      puts "This update changes the database. Backed up first to #{Freemon::Backup.for_app.create(dir)}"
    end
  end

  desc "Make the personal instance's owner and first book, unless a user already exists"
  task ensure_owner: :environment do
    Freemon::Personal.ensure_owner!
  end

  desc "Replace the primary database and stored files with the snapshot in FROM (stop the server first)"
  task restore: :environment do
    from = ENV["FROM"].presence or abort "Usage: bin/rails freemon:restore FROM=path"
    Freemon::Backup.for_app.restore(from)
    puts "Restored from #{from}"
  end
end

namespace :freemon do
  desc "Check every book's journal and accounts against their history (counts only; nothing is printed of the records)"
  task verify_history: :environment do
    found = Book.order(:id).map do |book|
      problems = LedgerHistory.inconsistencies(book)
      versions, of_accounts = book.ledger_versions.of_entries, book.ledger_versions.of_accounts
      puts "book #{book.id}: #{book.journal_entries.count} entries, #{versions.count} versions (#{versions.where(event: "baseline").count} baseline); " \
           "#{book.accounts.count} accounts, #{of_accounts.count} versions (#{of_accounts.where(event: "baseline").count} baseline); " \
           "#{problems.size} inconsistencies"
      problems.map(&:first).tally.each { |kind, count| puts "  #{kind}: #{count}" }
      # Not the history's business, but the place to see it: entries validation would refuse today.
      puts "  entries that don't balance: #{book.journal_entries.unbalanced.count}, entries without lines: #{book.journal_entries.without_lines.count}"
      problems.size
    end
    triggers = Freemon::LedgerGuard.installed?(ActiveRecord::Base.connection)
    puts "triggers: #{triggers ? "in place" : (Freemon::Demo.enabled? ? "none (demo)" : "MISSING")}"
    abort "The journal and its history disagree." if found.sum.positive? || !(triggers || Freemon::Demo.enabled?)
  end
end
