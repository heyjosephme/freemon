# frozen_string_literal: true

# 事業者情報 becomes the book's settings. A book can have several addresses and
# several bank accounts, one of each being its default, so the single address
# and bank account that business_profiles held move into tables of their own.
# A 請求書 or 領収書 says which ones it uses, and from now on an issued one
# carries a copy of the issuer's details (issuer_*), as it already does of the
# recipient's, so that it never follows the settings afterwards.
#
# No table is rebuilt. Rails would rebuild one to add a foreign key or to drop
# a column, and rebuilding the parent of an ON DELETE SET NULL key can null its
# children (see MoveEverythingIntoBooks), so those two steps are SQLite's own
# ALTER TABLE … ADD COLUMN … REFERENCES and ALTER TABLE … DROP COLUMN, which
# work in place. Nothing references business_profiles, so its old columns can
# go now; before they do, what was copied out of them is read back and
# compared, and any difference raises, which rolls everything back.
#
# It uses no application models, so it keeps working as they change.
class MoveIssuerDetailsIntoBookSettings < ActiveRecord::Migration[8.1]
  ADDRESS = %w[postal_code address].freeze
  BANK = %w[bank_name bank_branch bank_account_type bank_account_number bank_account_holder].freeze
  ISSUER = %w[trade_name name postal_code address phone email registration_number].freeze
  # 口座種別 as a document prints it.
  PRINTED_ACCOUNT_TYPE = "CASE profile.bank_account_type WHEN 1 THEN '当座' ELSE '普通' END"

  class Unchanged < StandardError; end

  def up
    create_table :business_addresses do |t|
      t.references :book, null: false, foreign_key: true
      t.string :label
      t.string :postal_code
      t.string :address
      t.boolean :is_default, default: false, null: false
      t.timestamps
    end
    create_table :bank_accounts do |t|
      t.references :book, null: false, foreign_key: true
      t.string :label
      t.string :bank_name
      t.string :branch
      t.integer :account_type, default: 0, null: false
      t.string :number
      t.string :holder
      t.boolean :is_default, default: false, null: false
      t.timestamps
    end
    # At most one default in a book; the models see to it that there is one.
    add_index :business_addresses, :book_id, unique: true, where: "is_default", name: "index_business_addresses_on_default_per_book"
    add_index :bank_accounts, :book_id, unique: true, where: "is_default", name: "index_bank_accounts_on_default_per_book"

    # Which address and bank account a document uses. Deleting one leaves the
    # document, which falls back to the book's default (a draft) or already
    # has its own copy (an issued one).
    execute "ALTER TABLE documents ADD COLUMN business_address_id integer REFERENCES business_addresses (id) ON DELETE SET NULL"
    execute "ALTER TABLE documents ADD COLUMN bank_account_id integer REFERENCES bank_accounts (id) ON DELETE SET NULL"
    add_index :documents, :business_address_id
    add_index :documents, :bank_account_id
    (ISSUER + BANK).each { |column| add_column :documents, issuer_column(column), :string }

    add_column :business_profiles, :registered_on, :date # インボイスの登録日

    move_addresses_and_bank_accounts
    record_issuer_on_issued_documents
    verify_moved

    (ADDRESS + BANK).each { |column| execute "ALTER TABLE business_profiles DROP COLUMN #{quote_column_name(column)}" }
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "The single address and bank account of a profile are gone. Restore the snapshot taken before the update instead."
  end

  private

  def issuer_column(column) = "issuer_#{column}"

  def filled(columns) = columns.map { |column| "TRIM(COALESCE(#{column}, '')) <> ''" }

  # Whatever a profile had becomes its book's one address and one bank
  # account, each the default. A profile with neither gets neither.
  def move_addresses_and_bank_accounts
    now = quote(connection.quoted_date(Time.current))
    execute <<~SQL.squish
      INSERT INTO business_addresses (book_id, postal_code, address, is_default, created_at, updated_at)
      SELECT book_id, postal_code, address, 1, #{now}, #{now} FROM business_profiles
      WHERE #{filled(ADDRESS).join(" OR ")} ORDER BY id
    SQL
    execute <<~SQL.squish
      INSERT INTO bank_accounts (book_id, bank_name, branch, account_type, number, holder, is_default, created_at, updated_at)
      SELECT book_id, bank_name, bank_branch, bank_account_type, bank_account_number, bank_account_holder, 1, #{now}, #{now} FROM business_profiles
      WHERE #{filled(BANK - %w[bank_account_type]).join(" OR ")} ORDER BY id
    SQL
  end

  # Documents issued before this had no copy of the issuer: their stored PDF
  # is what was issued, and stays what is served. Where one is drawn again
  # (nothing stored), it has been following the profile; it gets the profile
  # as it is today, and stops following. The bank account is printed on a
  # 請求書 only, and only when it has a bank name and a number.
  def record_issuer_on_issued_documents
    execute <<~SQL.squish
      UPDATE documents SET #{ISSUER.map { |column| "#{issuer_column(column)} = profile.#{column}" }.join(", ")}
      FROM business_profiles AS profile WHERE profile.book_id = documents.book_id AND documents.status <> 0
    SQL
    execute <<~SQL.squish
      UPDATE documents SET issuer_bank_name = profile.bank_name, issuer_bank_branch = profile.bank_branch,
        issuer_bank_account_type = #{PRINTED_ACCOUNT_TYPE},
        issuer_bank_account_number = profile.bank_account_number, issuer_bank_account_holder = profile.bank_account_holder
      FROM business_profiles AS profile WHERE profile.book_id = documents.book_id AND documents.status <> 0 AND documents.kind = 0
        AND #{filled(%w[profile.bank_name profile.bank_account_number]).join(" AND ")}
    SQL
  end

  # Every address and bank account a profile had is now a row of its book's,
  # with the same values, and there are no others.
  def verify_moved
    was = select_rows("SELECT book_id, postal_code, address FROM business_profiles WHERE #{filled(ADDRESS).join(" OR ")} ORDER BY book_id")
    now = select_rows("SELECT book_id, postal_code, address FROM business_addresses WHERE is_default ORDER BY book_id")
    raise Unchanged, "The addresses didn't arrive as they were (#{was.size} before, #{now.size} after). Nothing has been saved." unless was == now && now.size == count(:business_addresses)

    was = select_rows("SELECT book_id, #{BANK.join(", ")} FROM business_profiles WHERE #{filled(BANK - %w[bank_account_type]).join(" OR ")} ORDER BY book_id")
    now = select_rows("SELECT book_id, bank_name, branch, account_type, number, holder FROM bank_accounts WHERE is_default ORDER BY book_id")
    raise Unchanged, "The bank accounts didn't arrive as they were (#{was.size} before, #{now.size} after). Nothing has been saved." unless was == now && now.size == count(:bank_accounts)

    say "Moved #{count(:business_addresses)} addresses and #{count(:bank_accounts)} bank accounts out of #{count(:business_profiles)} profiles"
  end

  def count(table) = select_value("SELECT COUNT(*) FROM #{quote_table_name(table)}")
end
