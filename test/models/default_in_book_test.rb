# frozen_string_literal: true

require "test_helper"

# 既定: a book's addresses, and its bank accounts, have exactly one default
# while there are any (DefaultInBook). The same rules for both.
class DefaultInBookTest < ActiveSupport::TestCase
  KINDS = {
    "addresses" => [ :business_addresses, ->(n) { { address: "東京都渋谷区#{n}" } } ],
    "bank accounts" => [ :bank_accounts, ->(n) { { bank_name: "銀行#{n}", number: "000000#{n}" } } ]
  }.freeze

  KINDS.each do |name, (association, attributes)|
    test "#{name}: the first is the default, and later ones aren't unless asked" do
      records = book.public_send(association)
      assert_nil records.default

      first = records.create!(attributes.(1).merge(is_default: false)) # the first is, even so
      second = records.create!(attributes.(2))

      assert_equal [ true, false ], [ first, second ].map { |record| record.reload.is_default }
      assert_equal first, records.default
      assert_equal [ first, second ], records.default_first.to_a
    end

    test "#{name}: making another the default takes it from the one that was" do
      records = book.public_send(association)
      first, second, third = (1..3).map { |n| records.create!(attributes.(n)) }

      second.make_default!
      assert_equal [ false, true, false ], [ first, second, third ].map { |record| record.reload.is_default }

      third.update!(is_default: true) # the form's checkbox
      assert_equal [ third ], records.where(is_default: true).to_a
      assert_equal [ third, first, second ], records.default_first.to_a

      fourth = records.create!(attributes.(4).merge(is_default: true)) # a new one, ticked
      assert_equal [ fourth ], records.where(is_default: true).to_a
    end

    test "#{name}: the default can't simply be given up" do
      records = book.public_send(association)
      first = records.create!(attributes.(1))
      records.create!(attributes.(2))

      first.update!(is_default: false)

      assert first.reload.is_default
      assert_equal 1, records.where(is_default: true).count
    end

    test "#{name}: deleting the default hands it to the oldest left, and deleting another changes nothing" do
      records = book.public_send(association)
      first, second, third = (1..3).map { |n| records.create!(attributes.(n)) }
      third.make_default!

      second.destroy!
      assert_equal third, records.default

      third.destroy!
      assert_equal [ first ], records.where(is_default: true).to_a

      first.destroy!
      assert_nil records.default
      assert_equal true, records.create!(attributes.(5)).is_default # and the next one starts over
    end

    test "#{name}: each book has its own default, and the database refuses a second one" do
      other = create_book(user: user, name: "会社")
      mine = book.public_send(association).create!(attributes.(1))
      theirs = other.public_send(association).create!(attributes.(1))
      second = book.public_send(association).create!(attributes.(2))

      assert_equal [ true, true ], [ mine, theirs ].map { |record| record.reload.is_default }

      second.make_default!
      assert theirs.reload.is_default # another book's default is not this book's to take
      assert_raises(ActiveRecord::RecordNotUnique) { mine.update_columns(is_default: true) }
    end
  end

  test "an address needs an address or at least a postal code; its label is only for choosing" do
    assert_equal [ "住所を入力してください" ], book.business_addresses.new(label: "自宅").tap(&:valid?).errors[:address]
    assert book.business_addresses.new(postal_code: "150-0001").valid?

    address = book.business_addresses.create!(label: " 自宅 ", postal_code: "150-0001", address: "東京都渋谷区1-2-3")
    assert_equal "自宅", address.display_name
    assert_equal "150-0001 東京都渋谷区1-2-3", book.business_addresses.new(postal_code: "150-0001", address: "東京都渋谷区1-2-3").display_name
  end

  test "a bank account needs a bank and a number" do
    account = book.bank_accounts.new(branch: "渋谷支店")

    assert_not account.valid?
    assert_equal [ [ "銀行名を入力してください" ], [ "口座番号を入力してください" ] ], [ account.errors[:bank_name], account.errors[:number] ]

    account.update!(bank_name: "みずほ銀行", number: "7654321")
    assert_equal "みずほ銀行 渋谷支店 普通 7654321", account.display_name
    assert_equal "事業用", account.tap { |a| a.label = "事業用" }.display_name
  end

  test "a document refuses another book's address and bank account, and never prints them" do
    other = create_book(user: create_user, name: "他人の帳簿")
    their_address = other.business_addresses.create!(address: "他人の住所")
    their_bank = other.bank_accounts.create!(bank_name: "他人銀行", number: "9999999")
    book.create_business_profile!(name: "山田 太郎")
    book.business_addresses.create!(address: "自分の住所")

    document = book.documents.new(client: book.clients.create!(name: "テスト社"), issued_on: Date.new(2099, 6, 30),
                                  business_address: their_address, bank_account: their_bank)
    document.lines.build(description: "作業", unit_price: 10_000)

    assert_not document.valid?
    assert_equal [ [ "この帳簿の住所を選択してください" ], [ "この帳簿の振込先を選択してください" ] ],
                 [ document.errors[:business_address], document.errors[:bank_account] ]
    # Unsaved, as the preview draws it: its own book's default, or nothing.
    assert_equal "自分の住所", document.issuer.address
    assert_nil document.issuer.bank
  end
end
