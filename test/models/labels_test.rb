# frozen_string_literal: true

require "test_helper"

# What the models call their choices and say about mistakes, in the language
# being read (config/locales: enums.… and activerecord.errors.…).
class LabelsTest < ActiveSupport::TestCase
  setup { @fiscal_year = book.fiscal_years.create!(year: 2099) }

  test "an enum's label follows the language" do
    expense = @fiscal_year.expenses.new(purchase_channel: :online, kind: :asset)

    assert_equal "オンライン", expense.purchase_channel_label
    assert_equal [ [ "経費", "ordinary" ], [ "設備・資産", "asset" ] ], Expense.enum_choices(:kind)
    I18n.with_locale(:en) do
      assert_equal "Online", expense.purchase_channel_label
      assert_equal [ [ "Expense", "ordinary" ], [ "Equipment or asset", "asset" ] ], Expense.enum_choices(:kind)
    end
    assert_nil Client.new.payment_terms_label
  end

  test "a category is followed by the account it posts to, outside Japanese" do
    assert_equal "家賃・事務所", Expense.category_label("office")
    assert_equal "水道光熱費", Expense.category_label(:utilities)

    I18n.with_locale(:en) do
      assert_equal "Rent & office (地代家賃)", Expense.category_label("office")
      assert_equal "Equipment & fixtures (消耗品費)", Expense.category_label("equipment")
      assert_equal "Utilities (水道光熱費)", Expense.category_label("utilities") # named after its account: once
      assert_equal "家賃・事務所", Expense.category_name("office") # the Japanese name, for CSV files
    end
  end

  test "categories are listed in the forms' order, each with a label, in every language" do
    assert_equal Expense.categories.keys.sort, Expense::CATEGORY_ORDER.sort
    I18n.available_locales.each do |locale|
      I18n.with_locale(locale) { assert_equal Expense::CATEGORY_ORDER, Expense.category_choices.map(&:last) }
    end
  end

  test "every value of every enum has a label in every language" do
    enums = { Expense => %i[category purchase_channel kind accounting_method], Deduction => %i[deduction_type],
              FiscalYear => %i[submission consumption_tax_timing], Client => %i[payment_terms], Document => %i[kind status],
              DocumentLine => %i[tax_rate] }

    I18n.available_locales.each do |locale|
      I18n.with_locale(locale) do
        enums.each do |model, attributes|
          attributes.each { |attribute| assert model.enum_choices(attribute).all? { |label, _value| label.present? }, "#{model} #{attribute} in #{locale}" }
        end
        assert_equal 3, RecurringExpense.interval_choices.size
        assert_equal 2, Client.honorific_choices.size
        assert_equal 2, BankAccount.account_type_choices.size
        assert Book.new.entity_type_label.present?
      end
    end
  end

  test "what is printed on a document stays Japanese, while the form that chooses it is explained" do
    client = book.clients.new(name: "株式会社テックコープ", honorific: :onchu)
    account = BankAccount.new(account_type: :ordinary)

    I18n.with_locale(:en) do
      assert_equal "御中", client.printed_honorific
      assert_equal [ "For an organisation (御中)", "onchu" ], Client.honorific_choices.first
      assert_equal "普通", account.printed_account_type
      assert_equal "Ordinary (普通)", account.account_type_label
      assert_equal "請求書", Document.new(kind: :invoice).printed_kind
      assert_equal "Invoice", Document.new(kind: :invoice).kind_label
    end
  end

  test "a validation message is a sentence in the language being read" do
    expense = @fiscal_year.expenses.new(amount: 150_000, kind: :asset, accounting_method: :immediate_expense, date: Date.new(2099, 5, 1))

    expense.valid?
    assert_equal [ "入力してください" ], expense.errors[:description]
    assert_equal [ "全額経費（少額の減価償却資産）は10万円未満の資産だけです" ], expense.errors[:accounting_method]

    I18n.with_locale(:en) do
      expense.valid?
      assert_equal [ "Please fill this in" ], expense.errors[:description]
      assert_equal [ "Expensing in full as a low-value depreciable asset (少額の減価償却資産) is only for assets under ¥100,000" ], expense.errors[:accounting_method]
    end
  end

  test "a message with a figure in it carries the figure in every language" do
    @fiscal_year.expenses.create!(description: "機材", amount: 290_000, kind: :asset, accounting_method: :small_asset_special, date: Date.new(2099, 5, 1))
    9.times { |i| @fiscal_year.expenses.create!(description: "機材#{i}", amount: 290_000, kind: :asset, accounting_method: :small_asset_special, date: Date.new(2099, 5, 2)) }
    over = @fiscal_year.expenses.new(description: "もう一台", amount: 290_000, kind: :asset, accounting_method: :small_asset_special, date: Date.new(2099, 6, 1))

    over.valid?
    assert_equal [ "少額減価償却資産の特例は年300万円までです（この年の残り ¥100,000）" ], over.errors[:accounting_method]
    I18n.with_locale(:en) do
      over.valid?
      assert_match(/\(¥100,000 left this year\)\z/, over.errors[:accounting_method].sole)
    end
  end

  test "a 定期経費's schedule and period read naturally in each language" do
    rent = book.recurring_expenses.new(description: "家賃", starts_on: Date.new(2030, 1, 31))
    water = book.recurring_expenses.new(description: "水道", interval_months: 2, starts_on: Date.new(2030, 4, 10), ends_on: Date.new(2030, 9, 30))
    domain = book.recurring_expenses.new(description: "ドメイン", interval_months: 12, starts_on: Date.new(2030, 4, 1))

    assert_equal [ "毎月末日", "2か月ごと（偶数月）10日", "毎年4月1日" ], [ rent, water, domain ].map(&:schedule_label)
    assert_equal [ "2030年1月〜", "2030年4月〜2030年9月" ], [ rent, water ].map(&:period_label)
    I18n.with_locale(:en) do
      assert_equal [ "Monthly on the last day", "Every 2 months (even months) on day 10", "Every April, on day 1" ], [ rent, water, domain ].map(&:schedule_label)
      assert_equal [ "From Jan 2030", "Apr 2030 – Sep 2030" ], [ rent, water ].map(&:period_label)
    end
  end

  test "the tax services name what they estimate in the language being read" do
    assert_equal "住民税 概算", TaxReserveEstimator.new(@fiscal_year).calculate[:components][2].label
    assert_equal "小規模企業共済", TaxSavingSimulator.new(@fiscal_year).instruments.first.name

    I18n.with_locale(:en) do
      assert_equal "Resident tax (住民税), estimate", TaxReserveEstimator.new(@fiscal_year).calculate[:components][2].label
      assert_equal "Small Enterprise Mutual Aid (小規模企業共済)", TaxSavingSimulator.new(@fiscal_year).instruments.first.name
      assert_match(/\AContributions/, TaxSavingSimulator.new(@fiscal_year).instruments.first.note)
    end
  end

  test "a file the receipt reader turns away is told why in the language being read" do
    assert_equal "ファイルが空です", rejection("").message
    I18n.with_locale(:en) do
      error = rejection("")
      assert_equal :empty, error.code # the code doesn't follow the language
      assert_equal "The file is empty", error.message
      assert_equal "This type of file isn't supported (application/octet-stream). JPEG, PNG, WebP, HEIC and PDF are", rejection("just some text").message
    end
  end

  private

  def rejection(bytes)
    assert_raises(ReceiptExtraction::Normalizer::Rejected) { ReceiptExtraction::Normalizer.new.call(bytes, filename: "x") }
  end
end
