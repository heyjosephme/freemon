# The language a user reads the interface in. Everyone who was here before
# languages keeps Japanese. Adding a column with a default doesn't rebuild the
# table, so nothing that points at users is touched.
class AddLocaleToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :locale, :string, null: false, default: "ja"
  end
end
