# frozen_string_literal: true

require "test_helper"

class ExpenseFilterTest < ActiveSupport::TestCase
  setup do
    @bank = book.bank_accounts.create!(label: "事業用", bank_name: "サンプル銀行", number: "1234567").account
    @owner = book.owner_account
    @year = book.fiscal_years.create!(year: 2099)
    rent = book.recurring_expenses.create!(description: "家賃", amount: 120_000, category: :office, starts_on: Date.new(2099, 1, 27))

    # In person, no receipt, no 支払元.
    @coffee = expense("コーヒー豆 ＡＢＣ", 450, :other, Date.new(2099, 1, 5), purchase_channel: :in_person)
    @adobe = expense("Adobe CC", 6_000, :software, Date.new(2099, 2, 10), payment_account: @bank, invoice_eligible: true,
                     payee: "ソフト直販ＳＨＯＰ")
    # ¥100,000 or more and still an ordinary expense: 資産？
    @monitor = expense("abcモニター", 120_000, :equipment, Date.new(2099, 2, 20), payment_account: @owner, invoice_eligible: false)
    @pc = expense("ＰＣ", 250_000, :equipment, Date.new(2099, 3, 1), payment_account: @bank, kind: :asset,
                  accounting_method: :normal_depreciation, useful_life: 4)
    @rent = expense("家賃 1月分", 120_000, :office, Date.new(2099, 1, 27), payment_account: @bank,
                    recurring_expense: rent, recurring_month: Date.new(2099, 1, 1))
    @stationery = expense("文房具", 6_000, :other, Date.new(2099, 2, 10), purchase_channel: :in_person, payment_account: @bank,
                          receipts: [ { io: StringIO.new("%PDF-1.4"), filename: "r.pdf", content_type: "application/pdf" } ])
  end

  test "without params it is the whole year, newest first, and not active" do
    filter = filter({})

    assert_equal [ @pc, @monitor, @stationery, @adobe, @rent, @coffee ], filter.results
    assert_not filter.active?
    assert_empty filter.to_params
  end

  test "q finds text in the description, whatever the case and width" do
    assert_equal [ @monitor, @coffee ], filter(q: "abc").results
    assert_equal [ @monitor, @coffee ], filter(q: "ＡＢＣ").results
    assert_equal [ @monitor, @coffee ], filter(q: " Abc ").results
    assert_equal [ @pc ], filter(q: "pc").results
    assert_equal [ @monitor ], filter(q: "ﾓﾆﾀｰ").results # half-width katakana
    assert_equal [ @adobe ], filter(q: "adobe　cc".tr("　", " ")).results
    assert_empty filter(q: "見つからない").results
    assert_predicate filter(q: "abc"), :active?
  end

  test "q finds text in the 支払先 too, with the same folding" do
    @stationery.update!(payee: "ﾎｼｿﾞﾗ書房")

    assert_equal [ @adobe ], filter(q: "shop").results
    assert_equal [ @adobe ], filter(q: "ｿﾌﾄ直販").results
    assert_equal [ @stationery ], filter(q: "ホシゾラ").results
    assert_equal [ @stationery ], filter(q: "書房").results
    assert_equal [ @stationery ], filter(q: "文房").results # still the description
  end

  test "a date range is inclusive, and either end can stand alone" do
    assert_equal [ @monitor, @stationery, @adobe ], filter(date_from: "2099-02-10", date_to: "2099-02-20").results
    assert_equal [ @pc, @monitor ], filter(date_from: "2099-02-20").results
    assert_equal [ @rent, @coffee ], filter(date_to: "2099-01-27").results
    assert_equal [ @rent ], filter(date_from: "2099/1/27", date_to: "２０９９-０１-２７").results
    assert_predicate filter(date_to: "2099-01-27"), :active?
    assert_predicate filter(date_to: "2099-01-27"), :date_range?
  end

  test "a range the wrong way round finds nothing, and an invalid date is ignored" do
    reversed = filter(date_from: "2099-03-01", date_to: "2099-01-01")
    assert_empty reversed.results
    assert_predicate reversed, :active?
    assert_equal({ date_from: "2099-03-01", date_to: "2099-01-01" }, reversed.to_params)

    [ "2099-02-30", "2099-13-01", "yesterday", "20990210", "2099-02", "0000-00-00", [ "2099-02-10" ], { a: "2099-02-10" } ].each do |junk|
      filter = filter(date_from: junk, date_to: junk)
      assert_not filter.active?, junk.inspect
      assert_equal 6, filter.results.size
    end

    half = filter(date_from: "nonsense", date_to: "2099-01-27")
    assert_nil half.date_from
    assert_equal [ @rent, @coffee ], half.results
  end

  test "a date range replaces the month, which leaves the clean params" do
    filter = filter(month: "1", date_from: "2099-02-01", date_to: "2099-02-28")
    assert_nil filter.month
    assert_equal [ @monitor, @stationery, @adobe ], filter.results
    assert_equal({ date_from: "2099-02-01", date_to: "2099-02-28" }, filter.to_params)

    assert_equal({ date_to: "2099-02-28" }, filter(month: "1", date_to: "2099-02-28").to_params)
    assert_equal({ month: 1 }, filter(month: "1", date_from: "2099-02-31").to_params) # an invalid date replaces nothing
  end

  test "date, amount and 支払先 together" do
    @rent.update!(payee: "青葉不動産管理")
    @pc.update!(payee: "青葉電機")

    filter = filter(date_from: "2099-01-01", date_to: "2099-02-28", amount_min: "100000", amount_max: "200000", q: "青葉")
    assert_equal [ @rent ], filter.results
    assert_equal({ q: "青葉", date_from: "2099-01-01", date_to: "2099-02-28", amount_min: 100_000, amount_max: 200_000 }, filter.to_params)
    assert_equal [ @pc, @rent ], filter(date_from: "2099-01-01", amount_min: "100000", q: "青葉").results
  end

  test "month is the month of the expense's date" do
    assert_equal [ @rent, @coffee ], filter(month: "1").results
    assert_equal [ @monitor, @stationery, @adobe ], filter(month: "02").results
    assert_empty filter(month: "12").results
  end

  test "category" do
    assert_equal [ @pc, @monitor ], filter(category: "equipment").results
    assert_equal [ @rent ], filter(category: "office").results
  end

  test "payment source: an account, or none recorded" do
    assert_equal [ @pc, @stationery, @adobe, @rent ], filter(payment_account_id: @bank.id.to_s).results
    assert_equal [ @monitor ], filter(payment_account_id: @owner.id.to_s).results
    assert_equal [ @coffee ], filter(payment_account_id: "none").results
  end

  test "amounts are inclusive at both ends" do
    assert_equal [ @pc, @monitor, @rent ], filter(amount_min: "120000").results
    assert_equal [ @stationery, @adobe, @coffee ], filter(amount_max: "6000").results
    assert_equal [ @monitor, @stationery, @adobe, @rent ], filter(amount_min: "6000", amount_max: "120000").results
    assert_equal [ @monitor, @rent ], filter(amount_min: "１２０，０００", amount_max: "¥120,000").results
    assert_empty filter(amount_min: "500", amount_max: "100").results
  end

  test "needs: what the list flags" do
    assert_equal [ @coffee ], filter(needs: "receipt").results
    assert_equal [ @monitor ], filter(needs: "no_invoice").results # unset isn't flagged
    assert_equal [ @monitor ], filter(needs: "asset_check").results # not the asset, not the 定期経費's bill
  end

  test "the scopes agree with what the list asks each expense" do
    all = @year.expenses.to_a

    assert_equal all.select(&:receipt_missing?).sort_by(&:id), @year.expenses.receipt_missing.order(:id).to_a
    assert_equal all.select(&:asset_check?).sort_by(&:id), @year.expenses.asset_check.order(:id).to_a
    assert_equal all.select { |expense| expense.invoice_eligible == false }, @year.expenses.no_invoice.to_a
  end

  test "filters combine with AND" do
    assert_equal [ @stationery ], filter(month: "2", payment_account_id: @bank.id.to_s, amount_max: "6000", q: "文").results
    assert_empty filter(month: "1", needs: "asset_check").results
  end

  test "sorting, with ties broken by id in the same direction" do
    assert_equal [ @pc, @rent, @monitor, @stationery, @adobe, @coffee ], filter(sort: "amount").results
    assert_equal [ @coffee, @adobe, @stationery, @monitor, @rent, @pc ], filter(sort: "amount", dir: "asc").results
    assert_equal [ @coffee, @rent, @adobe, @stationery, @monitor, @pc ], filter(dir: "asc").results
    assert_not filter(sort: "amount").active?
  end

  test "invalid values are ignored, not raised" do
    junk = { q: [ "a" ], month: "13", category: "nonsense", payment_account_id: "abc", amount_min: "-5", amount_max: "1e3",
             needs: "everything", sort: "description; DROP TABLE expenses", dir: "sideways" }
    filter = filter(junk)

    assert_not filter.active?
    assert_empty filter.to_params
    assert_equal 6, filter.results.size
    assert_equal @pc, filter.results.first

    assert_not filter(q: "   ", month: "0", payment_account_id: "999999999", amount_min: { a: 1 }).active?
    assert_not filter(ActionController::Parameters.new(q: { a: "b" }, month: [ "1" ])).active?
  end

  test "to_params holds only what was understood, and no defaults" do
    filter = filter(q: " ABC ", month: "02", category: "equipment", needs: "bogus", sort: "date", dir: "desc", other: "x", return_to: "dashboard")
    assert_equal({ q: "ABC", month: 2, category: "equipment" }, filter.to_params)

    assert_equal({ month: 2, sort: "amount", dir: "asc" }, filter(month: "2", sort: "amount", dir: "asc").to_params)
    assert_equal({ sort: "amount", dir: "asc" }, filter(month: "2", sort: "amount", dir: "asc").cleared)
  end

  test "a heading's link sorts by its column, and turns the order round when it already does" do
    assert_equal({ month: 2, sort: "amount", dir: "desc" }, filter(month: "2").sorted_by("amount"))
    assert_equal({ month: 2, sort: "amount", dir: "asc" }, filter(month: "2", sort: "amount").sorted_by("amount"))
    assert_equal({ month: 2, sort: "date", dir: "asc" }, filter(month: "2").sorted_by("date"))
    assert_equal({ month: 2 }, filter(month: "2", sort: "amount", dir: "asc").sorted_by("date"))
  end

  test "the choices are the form's, plus an account only this year's expenses still use" do
    retired = book.bank_accounts.create!(label: "旧口座", bank_name: "サンプル銀行", number: "7654321")
    account = retired.account
    old = expense("旧口座から", 1_000, :other, Date.new(2099, 4, 1), payment_account: account)
    retired.destroy!

    filter = filter(payment_account_id: account.id.to_s)

    assert_equal [ "事業用口座（事業用）", "個人のお金・カード", account.label ], filter.payment_sources.map(&:first)
    assert_equal [ old ], filter.results
  end

  test "none is offered when an expense has no 支払元, when the form offers its blank, and while it is chosen" do
    assert_predicate filter({}), :none_offered? # コーヒー豆 has none

    @coffee.update!(payment_account: @bank)
    assert_not filter({}).none_offered?
    assert_predicate filter(payment_account_id: "none"), :none_offered?
    assert_empty filter(payment_account_id: "none").results

    other = create_book # no bank accounts: the form offers the plain 普通預金
    plain = ExpenseFilter.new(other.fiscal_years.create!(year: 2099).expenses, {}, book: other)
    assert_predicate plain, :none_offered?
    assert_equal "普通預金（口座の指定なし）", plain.none_label # the form's label, where the form has the choice
    assert_nil filter({}).none_label
  end

  test "another book's account is not a choice, and shows nothing of that book" do
    theirs = create_book
    their_bank = theirs.bank_accounts.create!(bank_name: "よその銀行", number: "1111111").account
    their_year = theirs.fiscal_years.create!(year: 2099)
    their_year.expenses.create!(description: "よその経費", amount: 999, date: Date.new(2099, 1, 1), payment_account: their_bank)

    filter = filter(payment_account_id: their_bank.id.to_s)

    assert_nil filter.payment_account_id
    assert_not filter.active?
    assert_equal 6, filter.results.size
    assert(filter.results.all? { |expense| expense.fiscal_year == @year })
    assert_not_includes filter.payment_sources.map(&:last), their_bank.id
  end

  private

  def expense(description, amount, category, date, purchase_channel: :online, **attributes)
    @year.expenses.create!(description: description, amount: amount, category: category, date: date,
                           purchase_channel: purchase_channel, **attributes)
  end

  def filter(params) = ExpenseFilter.new(@year.expenses, params, book: book)
end
