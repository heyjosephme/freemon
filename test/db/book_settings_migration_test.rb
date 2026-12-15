# frozen_string_literal: true

require "test_helper"
require "open3"

# 事業者情報's one address and one bank account move into the book's lists
# (MoveIssuerDetailsIntoBookSettings). The dump is a database from before
# books, with a profile, an issued 請求書 (two of them), a draft, an issued
# 領収書 and a voided 請求書; the probe migrates it in a scratch database and
# reports what it finds. Variants of the profile are made by rewriting its row.
class BookSettingsMigrationTest < ActiveSupport::TestCase
  PROBE = "test/support/book_settings_migration/probe.rb"
  DUMP = "books_migration/before_20261213070000.sql"
  PROFILE = "INSERT INTO business_profiles VALUES(1,'フリーモン制作室','山田 太郎','150-0001','東京都渋谷区神宮前1-2-3',NULL,'taro@example.com','T1234567890123'," \
            "'サンプル銀行','渋谷支店',0,'1234567','ヤマダ タロウ','2026-11-20 01:00:00','2026-11-20 01:00:00');"
  ISSUER = { "trade_name" => "フリーモン制作室", "name" => "山田 太郎", "postal_code" => "150-0001", "address" => "東京都渋谷区神宮前1-2-3",
             "phone" => nil, "email" => "taro@example.com", "registration_number" => "T1234567890123" }.freeze
  BANK = { "bank_name" => "サンプル銀行", "branch" => "渋谷支店", "account_type" => "普通", "number" => "1234567", "holder" => "ヤマダ タロウ" }.freeze

  test "a profile with an address and a bank account: each becomes the book's default, and issued documents keep them" do
    result = migrated

    assert_equal [ { "book_id" => 1, "label" => nil, "postal_code" => "150-0001", "address" => "東京都渋谷区神宮前1-2-3", "is_default" => 1 } ], result["addresses"]
    assert_equal [ { "book_id" => 1, "label" => nil, "bank_name" => "サンプル銀行", "branch" => "渋谷支店", "account_type" => 0,
                     "number" => "1234567", "holder" => "ヤマダ タロウ", "is_default" => 1 } ], result["bank_accounts"]

    # Issued and voided documents carry the issuer now; a 領収書 has no 振込先.
    assert_equal %w[INV-2026-001 INV-2026-003 REC-2026-001 INV-2026-004], result["recorded"]
    with_bank = ISSUER.merge("bank" => BANK)
    assert_equal({ "INV-2026-001" => with_bank, "INV-2026-002" => with_bank, "INV-2026-003" => with_bank,
                   "REC-2026-001" => ISSUER.merge("bank" => nil), "INV-2026-004" => with_bank }, result["issuers"])
    assert_unharmed result
  end

  test "a profile with neither gets neither, and its documents print none" do
    result = migrated(PROFILE => PROFILE.sub("'150-0001','東京都渋谷区神宮前1-2-3'", "NULL,''")
                                        .sub("'サンプル銀行','渋谷支店',0,'1234567','ヤマダ タロウ'", "NULL,' ',0,NULL,NULL"))

    assert_equal [ [], [] ], result.values_at("addresses", "bank_accounts")
    bare = ISSUER.merge("postal_code" => nil, "address" => nil, "bank" => nil)
    assert_equal [ bare ], result["issuers"].values.map { |issuer| issuer.merge("address" => issuer["address"].presence) }.uniq
    assert_equal 4, result["recorded"].size # the issuer's name is still recorded
    assert_unharmed result
  end

  test "half-filled details are kept as they were: a postal code alone, a 当座 account, a bank without a number" do
    result = migrated(PROFILE => PROFILE.sub("'150-0001','東京都渋谷区神宮前1-2-3'", "'150-0001',NULL")
                                        .sub("'サンプル銀行','渋谷支店',0,'1234567','ヤマダ タロウ'", "'サンプル銀行',NULL,1,NULL,NULL"))

    assert_equal [ [ "150-0001", nil ] ], result["addresses"].map { |row| row.values_at("postal_code", "address") }
    assert_equal [ [ "サンプル銀行", nil, 1, nil, nil, 1 ] ], result["bank_accounts"].map { |row| row.values_at("bank_name", "branch", "account_type", "number", "holder", "is_default") }
    # Without a number nothing was printed before, and nothing is now.
    assert_equal [ ISSUER.merge("address" => nil, "bank" => nil) ], result["issuers"].values.uniq
    assert_unharmed result

    checking = migrated(PROFILE => PROFILE.sub("'渋谷支店',0,", "'渋谷支店',1,"))
    assert_equal "当座", checking["issuers"]["INV-2026-001"]["bank"]["account_type"]
  end

  test "a database with no profile at all migrates, with nothing recorded" do
    result = migrated(PROFILE => "")

    assert_equal [ [], [], [] ], result.values_at("addresses", "bank_accounts", "recorded")
    assert_unharmed result
  end

  private

  # Nothing that was there before is different, the old columns are gone, and
  # no document points at an address or account yet.
  def assert_unharmed(result)
    assert_equal result["kept_before"], result["kept_after"]
    assert_operator result["kept_before"]["documents"].size, :>=, 5
    assert_equal %w[id trade_name name phone email registration_number created_at updated_at book_id registered_on], result["profile_columns"]
    assert_equal [ nil ], result["registered_on"].uniq + (result["registered_on"].empty? ? [ nil ] : [])
    assert_equal [ [ nil, nil ] ], result["links"].map { |row| row.last(2) }.uniq
    assert_equal [ 0, [ "ok" ] ], result.values_at("foreign_key_violations", "integrity")
  end

  def migrated(replacements = {})
    sql = file_fixture(DUMP).read
    replacements.each do |from, to|
      assert_includes sql, from
      sql = sql.sub(from, to)
    end

    Dir.mktmpdir do |dir|
      dump = File.join(dir, "dump.sql")
      File.write(dump, sql)
      environment = { "RAILS_ENV" => "test", "DATABASE_URL" => "sqlite3:#{File.join(dir, "settings.sqlite3")}" }
      output, errors, status = Open3.capture3(environment, "bin/rails", "runner", PROBE, dump, chdir: Rails.root.to_s)
      assert status.success?, "the probe failed:\n#{errors}"
      JSON.parse(output)
    end
  end
end
