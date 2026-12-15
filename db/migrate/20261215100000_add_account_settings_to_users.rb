# What the account page (/account) keeps about a user: the name they are shown
# by, and where mail is on (Freemon::Mail) the new address they asked for and
# haven't confirmed yet. Two nullable columns without defaults, added in place
# (ALTER TABLE ADD COLUMN), so SQLite doesn't rebuild users and nothing that
# points at it is touched.
class AddAccountSettingsToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :display_name, :string
    add_column :users, :unconfirmed_email_address, :string
  end
end
