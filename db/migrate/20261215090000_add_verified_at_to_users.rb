# When a user showed that their email address is theirs, by opening a link sent
# to it (only asked for where mail is configured: Freemon::Mail). Everyone who
# is here already counts as verified. A nullable column without a default is
# added in place (ALTER TABLE ADD COLUMN), so SQLite doesn't rebuild users and
# nothing that points at it is touched; the UPDATE uses no application model.
class AddVerifiedAtToUsers < ActiveRecord::Migration[8.1]
  def up
    add_column :users, :verified_at, :datetime
    execute "UPDATE users SET verified_at = created_at"
  end

  def down
    remove_column :users, :verified_at
  end
end
