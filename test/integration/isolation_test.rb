# frozen_string_literal: true

require "test_helper"
require "support/book_world"
require "pdf/reader"

# Nobody reaches another person's book. Two people each have a book with one
# of everything in it (BookWorld); the tests walk the app's own route table,
# so a new route is checked the day it is drawn, and a route this file doesn't
# know how to check fails "every route is accounted for".
class IsolationTest < ActionDispatch::IntegrationTest
  # Controllers that show or change a book's records, and which part of the book.
  AREA = {
    "fiscal_years" => :years, "revenues" => :years, "expenses" => :years, "deductions" => :years, "salary_incomes" => :years,
    "opening_balances" => :years, "exports" => :years,
    "journal_entries" => :journal, "accounts" => :journal, "journal_histories" => :journal,
    "recurring_expenses" => :recurring,
    "clients" => :billing, "documents" => :billing,
    "business_profiles" => :settings, "business_addresses" => :settings, "bank_accounts" => :settings,
    "books" => :books,
    "expense_receipts" => :files, "revenue_invoices" => :files
  }.freeze

  # Pages for someone who isn't signed in.
  PUBLIC = %w[sessions#new sessions#create passwords#new passwords#create passwords#edit passwords#update
              registrations#new registrations#create
              email_verifications#show email_verifications#create
              email_verifications#confirm email_verifications#verify
              email_changes#show email_changes#update].freeze
  # For anyone, signed in or not: the language switcher changes a cookie and,
  # for a signed-in user, their own setting. It touches no book.
  ANYONE = %w[locales#update].freeze
  # Needs a sign-in, but touches no book: the way out, and the user's own
  # name, language, password and address (AccountSettingsTest).
  ACCOUNT = %w[sessions#destroy account_settings#show account_settings#update account_settings#password
               account_settings#email account_settings#cancel_email manuals#index manuals#show].freeze
  # Not the app's own: Rails' health check and Turbo's static pages. There is
  # nothing else; in particular no Active Storage route (see FilesTest).
  FRAMEWORK = [ %r{\Arails/health\z}, %r{\Aturbo/native/navigation\z} ].freeze

  Route = Data.define(:verb, :controller, :action, :parts) do
    def name = "#{controller}##{action}"
    def to_s = "#{verb} #{name}"
  end

  ROUTES = Rails.application.routes.routes.flat_map do |route|
    controller, action = route.defaults.values_at(:controller, :action)
    next [] unless controller

    route.verb.split("|").map { |verb| Route.new(verb:, controller:, action:, parts: route.required_parts) }
  end.uniq.freeze

  BOOK_ROUTES = ROUTES.select { |route| AREA.key?(route.controller) }.freeze

  setup do
    @mine = BookWorld.new(self, marker: "自分")
    @theirs = BookWorld.new(self, marker: "他人")
  end

  test "every route is accounted for" do
    unknown = ROUTES.reject do |route|
      AREA.key?(route.controller) || PUBLIC.include?(route.name) || ANYONE.include?(route.name) || ACCOUNT.include?(route.name) ||
        FRAMEWORK.any? { |pattern| pattern.match?(route.controller) }
    end

    assert_empty unknown.map(&:to_s), <<~MESSAGE
      These routes aren't covered by the isolation tests. For a page of book data, add its controller to
      IsolationTest::AREA and a record for its :id to BookWorld#record_for; then every check here applies to it.
    MESSAGE
  end

  test "signed out, every page and action of a book leads to the sign-in page" do
    before = @mine.fingerprint

    problems = (BOOK_ROUTES + ROUTES.select { |route| ACCOUNT.include?(route.name) }).filter_map do |route|
      request_route(route, ids(route) { @mine })
      "#{route} answered #{response.status}" unless response.redirect? && response.location == new_session_url
    end

    assert_empty problems
    assert_equal before, @mine.fingerprint
  end

  test "another person's ids are a 404, in every route that takes one, and their book is untouched" do
    sign_in @mine.user
    before = @theirs.fingerprint

    problems = BOOK_ROUTES.reject { |route| route.parts.empty? }.flat_map do |route|
      foreign_ids(route).filter_map do |label, params|
        request_route(route, params)
        "#{route} with #{label} answered #{response.status}" unless response.not_found?
      end
    end

    assert_empty problems
    assert_equal before, @theirs.fingerprint
  end

  test "no page shows another person's records" do
    sign_in @mine.user

    problems = BOOK_ROUTES.select { |route| route.verb == "GET" }.filter_map do |route|
      request_route(route, ids(route) { @mine })
      if response.status >= 400
        "#{route} answered #{response.status} for its owner"
      elsif response.media_type == "text/html" && response.body.include?(@theirs.marker)
        "#{route} shows #{response.body[/[^<>]*#{@theirs.marker}[^<>]*/]}"
      end
    end

    assert_empty problems
  end

  test "each person's own pages show their own records" do
    sign_in @mine.user

    get fiscal_year_expenses_url(@mine.fiscal_year)
    assert_select "td", text: /自分の文房具/

    sign_in @theirs.user
    get fiscal_year_expenses_url(@theirs.fiscal_year)
    assert_select "td", text: /他人の文房具/
    assert_no_match(/自分/, response.body)
  end

  # --- ids passed as parameters rather than in the path

  test "複製 can't copy another person's revenue" do
    sign_in @mine.user

    get new_fiscal_year_revenue_url(@mine.fiscal_year, from_revenue: @theirs.revenue.id)

    assert_response :success
    assert_no_match(/他人/, response.body)
    assert_select "input[name='revenue[client_name]']:not([value])" # a blank form, as without the parameter
  end

  test "総勘定元帳 doesn't open another person's account" do
    sign_in @mine.user

    get general_ledger_fiscal_year_url(@mine.fiscal_year, account_id: @theirs.account.id)
    assert_response :not_found

    get general_ledger_fiscal_year_url(@mine.fiscal_year, account_id: @mine.account.id)
    assert_response :success
    assert_select "option", text: /他人費/, count: 0
  end

  test "a journal entry can't post to another person's accounts" do
    sign_in @mine.user
    lines = ->(debit_account) do
      { "0" => { account_id: debit_account.id, side: "debit", amount: 1_000 },
        "1" => { account_id: @mine.book.accounts.find_by!(code: "101").id, side: "credit", amount: 1_000 } }
    end

    assert_no_difference -> { JournalEntry.count } do
      post fiscal_year_journal_entries_url(@mine.fiscal_year),
           params: { journal_entry: { date: "2099-06-01", description: "よその科目へ", lines_attributes: lines.(@theirs.account) } }
    end
    assert_response :unprocessable_entity

    assert_no_changes -> { @mine.journal_entry.reload.lines.pluck(:account_id).sort } do
      patch fiscal_year_journal_entry_url(@mine.fiscal_year, @mine.journal_entry), params: { journal_entry: { lines_attributes: {
        "0" => { id: @mine.journal_entry.lines.first.id, account_id: @theirs.account.id }
      } } }
    end
    assert_response :unprocessable_entity

    # The same entry on their own account is fine.
    assert_difference -> { @mine.fiscal_year.journal_entries.count }, 1 do
      post fiscal_year_journal_entries_url(@mine.fiscal_year),
           params: { journal_entry: { date: "2099-06-01", description: "自分の科目へ", lines_attributes: lines.(@mine.account) } }
    end
  end

  test "an expense, a 定期経費 and a sale can't name another person's account as 支払元 or 入金先" do
    sign_in @mine.user
    theirs = @theirs.bank_account.account

    post fiscal_year_expenses_url(@mine.fiscal_year),
         params: { expense: { description: "よその口座から", amount: 1_000, category: "other", business_ratio: 100, date: "2099-06-01", payment_account_id: theirs.id } }
    assert_nil @mine.book.expenses.find_by!(description: "よその口座から").payment_account

    patch fiscal_year_expense_url(@mine.fiscal_year, @mine.expense), params: { expense: { payment_account_id: theirs.id } }
    assert_not_equal theirs, @mine.expense.reload.payment_account

    patch recurring_expense_url(@mine.recurring_expense), params: { recurring_expense: { payment_account_id: theirs.id } }
    assert_not_equal theirs, @mine.recurring_expense.reload.payment_account

    post fiscal_year_revenues_url(@mine.fiscal_year),
         params: { revenue: { client_name: "よその口座へ", amount: 1_000, date: "2099-06-01", marked_received: "1", deposit_account_id: theirs.id } }
    assert_nil @mine.book.revenues.find_by!(client_name: "よその口座へ").deposit_account

    # Whatever reached the models would be refused there too.
    assert_predicate @mine.fiscal_year.expenses.build(description: "x", amount: 1, date: Date.new(2099, 6, 1), payment_account: theirs), :invalid?
    assert_predicate @mine.fiscal_year.revenues.build(client_name: "x", amount: 1, date: Date.new(2099, 6, 1), deposit_account: theirs), :invalid?
    assert_predicate @mine.book.recurring_expenses.build(description: "x", starts_on: Date.new(2099, 6, 1), payment_account: theirs), :invalid?
    assert_equal 0, JournalEntryLine.where(account: theirs).joins(:journal_entry).where(journal_entries: { fiscal_year: @mine.book.fiscal_years }).count
  end

  test "期首残高 only ever opens one's own accounts, and the forms offer only one's own" do
    sign_in @mine.user
    theirs = @theirs.bank_account.account
    before = @mine.book.opening_entry.lines.pluck(:account_id, :amount).sort

    patch fiscal_year_opening_balances_url(@mine.earlier_year), params: { amounts: { theirs.id => "777", @mine.bank_account.account.id => "1000000" } }

    assert_redirected_to fiscal_year_opening_balances_url(@mine.earlier_year)
    assert_equal before, @mine.book.reload.opening_entry.lines.pluck(:account_id, :amount).sort
    assert_equal 0, @mine.book.journal_entries.joins(:lines).where(journal_entry_lines: { account_id: theirs.id }).count

    [ fiscal_year_opening_balances_url(@mine.earlier_year), new_fiscal_year_expense_url(@mine.fiscal_year),
      new_fiscal_year_revenue_url(@mine.fiscal_year), new_recurring_expense_url, fiscal_year_url(@mine.fiscal_year) ].each do |url|
      get url
      assert_response :success
      assert_includes response.body, "自分の口座"
      assert_no_match(/他人/, response.body)
    end
  end

  test "入金済みにする and the dashboard's note only act on one's own book" do
    sign_in @mine.user
    unpaid = @theirs.fiscal_year.revenues.create!(client_name: "他人の未入金", amount: 1_000, date: Date.new(2099, 6, 1))
    @theirs.book.update!(received_notice: true)

    post receive_fiscal_year_revenue_url(@mine.fiscal_year, unpaid)
    assert_response :not_found
    post dismiss_received_notice_book_url(@theirs.book)
    assert_response :not_found

    assert_nil unpaid.reload.received_on
    assert @theirs.book.reload.received_notice
    get fiscal_year_url(@mine.fiscal_year)
    assert_no_match(/他人の未入金/, response.body)
    assert_select "#received-notice", count: 0
  end

  test "定期経費にする can't start from another person's expense" do
    sign_in @mine.user

    get new_recurring_expense_url(from_expense: @theirs.expense.id)

    assert_response :success
    assert_no_match(/他人/, response.body)
  end

  test "まとめて登録 and スキップ only work in one's own years" do
    sign_in @mine.user

    travel_to Time.zone.local(BookWorld::YEAR, 3, 10) do
      assert_no_difference -> { Expense.count } do
        post record_all_recurring_expenses_url, params: { fiscal_year_id: @theirs.fiscal_year.id }
      end
      assert_response :not_found

      # Mine has January to March waiting, and recording them leaves theirs waiting.
      assert_difference -> { @mine.book.expenses.count } => 3, -> { @theirs.book.expenses.count } => 0 do
        post record_all_recurring_expenses_url, params: { fiscal_year_id: @mine.fiscal_year.id }
      end
      assert_equal 3, @theirs.book.recurring_expenses.pending_in(BookWorld::YEAR).size
    end
  end

  test "the dashboard lists one's own bills that are due, not other people's" do
    sign_in @mine.user

    travel_to Time.zone.local(BookWorld::YEAR, 1, 28) do
      get fiscal_year_url(@mine.fiscal_year)

      assert_select "#catch-up", text: /自分の家賃/
      assert_no_match(/他人の家賃/, response.body)
    end
  end

  test "a new 請求書 can't be copied from, based on or addressed to another person's records" do
    sign_in @mine.user

    { copy_from: @theirs.document.id, from_document: @theirs.issued_document.id, client_id: @theirs.client.id }.each do |param, id|
      get new_document_url(param => id)

      assert_response :success, "with #{param}"
      assert_no_match(/他人/, response.body, "with #{param}")
    end
    # The same with one's own shows what was asked for.
    get new_document_url(copy_from: @mine.document.id)
    assert_select "input[name='document[subject]'][value='自分への請求 (6月分)']"
  end

  test "a 請求書 can't be saved for another person's client or as the receipt of their 請求書" do
    sign_in @mine.user
    line = { "0" => { description: "作業", quantity: 1, unit_price: 10_000 } }
    document = { issued_on: "2099-06-30", lines_attributes: line }

    assert_no_difference -> { Document.count } do
      post documents_url, params: { document: document.merge(client_id: @theirs.client.id) }
      assert_response :unprocessable_entity

      post documents_url, params: { document: document.merge(client_id: @mine.client.id, kind: "receipt", source_document_id: @theirs.issued_document.id) }
      assert_response :unprocessable_entity

      patch document_url(@mine.document), params: { document: { client_id: @theirs.client.id } }
      assert_response :unprocessable_entity
    end
    assert_equal @mine.client, @mine.document.reload.client
  end

  test "a 請求書 can't use another person's address or bank account, and neither can its preview" do
    sign_in @mine.user
    form = { client_id: @mine.client.id, issued_on: "2099-06-30", lines_attributes: { "0" => { description: "作業", quantity: 1, unit_price: 10_000 } } }
    theirs = { business_address_id: @theirs.business_address.id, bank_account_id: @theirs.bank_account.id }

    assert_no_difference -> { Document.count } do
      post documents_url, params: { document: form.merge(theirs) }
      assert_response :unprocessable_entity
    end
    assert_no_match(/他人/, response.body)
    patch document_url(@mine.document), params: { document: theirs }
    assert_response :unprocessable_entity
    assert_equal [ nil, nil ], @mine.document.reload.values_at(:business_address_id, :bank_account_id)

    # The preview draws one's own defaults instead.
    post preview_documents_url, params: { document: form.merge(theirs) }
    assert_response :success
    text = PDF::Reader.new(StringIO.new(response.body)).pages.flat_map { |page| page.runs.map(&:text) }.join(" ")
    assert_includes text, "自分銀行"
    assert_includes text, "自分県自分市1-2-3"
    assert_no_match(/他人/, text)

    get new_document_url
    assert_select "select[name='document[bank_account_id]'] option", count: 1, text: "自分の口座"
    assert_select "select[name='document[business_address_id]'] option", count: 1, text: "自分の自宅"
  end

  test "making an address or bank account the default leaves the other person's default alone" do
    sign_in @mine.user
    second = @mine.book.bank_accounts.create!(bank_name: "自分第二銀行", number: "2222222")

    post make_default_bank_account_url(second)

    assert_equal [ second, @theirs.bank_account ], [ @mine, @theirs ].map { |world| world.book.bank_accounts.default }
    assert_equal [ true, true ], [ @mine, @theirs ].map { |world| world.business_address.reload.is_default }
  end

  test "the preview doesn't draw a 請求書 addressed to another person's client" do
    sign_in @mine.user
    form = { issued_on: "2099-06-30", lines_attributes: { "0" => { description: "作業", quantity: 1, unit_price: 10_000 } } }

    post preview_documents_url, params: { document: form.merge(client_id: @theirs.client.id) }
    assert_response :unprocessable_entity
    assert_equal I18n.t("documents.preview.client"), response.body

    post preview_documents_url, params: { document: form.merge(client_id: @mine.client.id) }
    assert_response :success
    assert_equal "application/pdf", response.media_type
  end

  test "事業者情報 is one's own: saving it leaves the other person's as it was" do
    sign_in @mine.user

    get business_profile_url
    assert_select "dd", text: "自分事務所"

    patch business_profile_url, params: { business_profile: { trade_name: "自分の新しい屋号" } }
    assert_equal [ "自分の新しい屋号", "他人事務所" ], [ @mine, @theirs ].map { |world| world.book.reload.business_profile.trade_name }
  end

  # --- several books

  test "the session can't be pointed at another person's book" do
    session = sign_in @mine.user

    post switch_book_url(@theirs.book)
    assert_response :not_found
    assert_nil session.reload.book_id

    # Even a session row that somehow names their book shows one's own.
    session.update_columns(book_id: @theirs.book.id)
    get fiscal_years_url
    assert_response :success
    assert_no_match(/他人/, response.body)
    get fiscal_year_url(@theirs.fiscal_year)
    assert_response :not_found
  end

  private

  def request_route(route, params)
    path = Rails.application.routes.url_for(controller: route.controller, action: route.action, only_path: true, **params)
    process(route.verb.downcase.to_sym, path)
  end

  # The route's path parameters, each from the world the block picks for it.
  def ids(route)
    route.parts.to_h { |part| [ part, yield(part).record_for(route.controller, part).id ] }
  end

  # Every way of putting at least one of their ids into the path: theirs
  # throughout, and for a nested route each mix of mine and theirs.
  def foreign_ids(route)
    (1..route.parts.size).flat_map { |count| route.parts.combination(count).to_a }.to_h do |foreign|
      [ "their #{foreign.join(" and ")}", ids(route) { |part| foreign.include?(part) ? @theirs : @mine } ]
    end
  end
end
