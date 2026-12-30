# frozen_string_literal: true

# The history's triggers (Freemon::LedgerGuard), put in place at boot wherever
# the table exists: a database loaded from db/schema.rb has none until then.
# LedgerHistory installs them before every write as well, so this is only what
# makes them appear before the first one.
#
# Not in test: a test's writes are rolled back, triggers included, and the
# demo's tests need a database that has none. And only for a database file
# that is already there, so that a task with no database (assets:precompile
# in the image build) doesn't create an empty one by asking.
Rails.application.config.after_initialize do
  next if Rails.env.test?

  database = ActiveRecord::Base.connection_db_config
  next unless database.adapter == "sqlite3" && File.size?(File.expand_path(database.database, Rails.root))

  ActiveRecord::Base.connection_pool.with_connection do |connection|
    Freemon::LedgerGuard.install(connection) if connection.table_exists?(Freemon::LedgerGuard::TABLE)
  end
rescue ActiveRecord::ActiveRecordError => error
  Rails.logger.warn("The history's triggers could not be checked at boot: #{error.message}")
end
