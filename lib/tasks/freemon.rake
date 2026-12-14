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
