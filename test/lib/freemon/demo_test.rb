# frozen_string_literal: true

require "test_helper"

class Freemon::DemoTest < ActiveSupport::TestCase
  setup do
    load Rails.root.join("db/seeds.rb") # the chart of accounts
  end

  teardown do
    Rails.configuration.x.demo = false
  end

  test "the sample data covers last year in full and this year up to last month" do
    travel_to Time.zone.local(2098, 6, 10) do
      Freemon::Demo.seed_sample_data

      assert_equal [ 2097, 2098 ], FiscalYear.order(:year).pluck(:year)
      last_year, this_year = FiscalYear.order(:year).to_a
      assert_equal 12, last_year.revenues.where(client_name: "株式会社テックコープ").count
      assert_equal Date.new(2098, 5, 31), this_year.revenues.maximum(:date)
      assert_equal 3, last_year.expenses.asset.count
      # June's two bills wait on the dashboard; every earlier month is recorded.
      assert_equal [ Date.new(2098, 6, 26), Date.new(2098, 6, 27) ], RecurringExpense.pending_in(2098).map(&:date)
      assert_empty RecurringExpense.pending_in(2097)
      assert JournalEntry.exists?

      # May's 請求書 is issued and linked to May's sale; June's is a draft.
      invoice = Document.issued.sole
      assert_equal [ "INV-2098-001", Date.new(2098, 5, 31), 550_000 ], [ invoice.number, invoice.issued_on, invoice.totals.total ]
      assert_equal this_year.revenues.find_by(client_name: "株式会社テックコープ", date: Date.new(2098, 5, 31)), invoice.revenue
      assert_equal "INV-2098-002", Document.draft.sole.number
      assert BusinessProfile.exists?
    end
  end

  test "reset refuses to run outside demo mode and leaves the data alone" do
    fiscal_year = FiscalYear.create!(year: 2099)
    fiscal_year.revenues.create!(client_name: "実在の取引先", amount: 100_000, date: Date.new(2099, 1, 31))

    assert_raises(Freemon::Demo::NotDemoError) { Freemon::Demo.reset! }
    assert_raises(Freemon::Demo::NotDemoError) { DemoResetJob.perform_now }
    assert Revenue.exists?(client_name: "実在の取引先")
  end

  test "reset in demo mode replaces what visitors entered with the sample data" do
    Rails.configuration.x.demo = true
    fiscal_year = FiscalYear.create!(year: 2099)
    fiscal_year.revenues.create!(client_name: "訪問者の入力", amount: 100_000, date: Date.new(2099, 1, 31))
    Account.create!(code: "999", name: "訪問者の科目", account_type: :expense)
    BusinessProfile.create!(name: "訪問者")
    visitor = Client.create!(name: "訪問者の取引先")
    Document.new(client: visitor, issued_on: Date.new(2099, 1, 31)).tap { |d| d.lines.build(description: "訪問者の明細", unit_price: 1_000) }.save!

    Freemon::Demo.reset!

    assert_not Revenue.exists?(client_name: "訪問者の入力")
    assert_not Account.exists?(code: "999")
    assert_not Client.exists?(name: "訪問者の取引先")
    assert_not DocumentLine.exists?(description: "訪問者の明細")
    assert_equal "フリーモン制作室", BusinessProfile.sole.trade_name
    assert_equal 0, ActiveStorage::Blob.count # the demo's issued 請求書 stores no PDF
    assert_equal [ Date.current.year - 1, Date.current.year ], FiscalYear.order(:year).pluck(:year)
    assert Account.exists?(code: "401")
  end
end
