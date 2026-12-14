# frozen_string_literal: true

# The app's navigation: a column down the left on wide screens, a bar across the
# top (links in one scrolling row) on narrow ones. Everything but 請求書・領収書
# (with 取引先 and 事業者情報), 定期経費 and 勘定科目 belongs to a fiscal year, so
# the links point into the year being viewed, or the home year on pages that
# have none.
class Components::Sidebar < Components::Base
  # One scrolling row on narrow screens; in the column a long label ("Income
  # statement (損益計算書)") wraps instead of being cut off.
  ITEM = "flex items-center gap-2.5 whitespace-nowrap rounded-md px-3 py-1.5 text-sm lg:whitespace-normal lg:leading-snug"
  HEADING = "hidden lg:block px-3 pt-5 pb-1 text-xs font-medium text-subtle"

  # `fiscal_years` are the current book's, newest first. `books` are the
  # signed-in user's, for the switcher that appears once there are two; none
  # in the demo. `user` is whoever signed in; nil where there is no login screen.
  def initialize(fiscal_years: [], active_fiscal_year: nil, current_path: nil, book: nil, books: [], user: nil)
    @user = user
    @book = book
    @books = books
    @fiscal_years = fiscal_years
    @active = active_fiscal_year if active_fiscal_year&.persisted?
    @year = @active || home_year
    @current_path = current_path
  end

  def view_template
    nav(class: "bg-surface border-b border-line lg:sticky lg:top-0 lg:h-screen lg:w-56 lg:shrink-0 lg:overflow-y-auto lg:border-b-0 lg:border-r") do
      div(class: "flex items-center justify-between gap-4 px-4 pt-4 lg:block lg:px-5 lg:pt-6") do
        a(href: root_path, class: "font-display text-2xl font-semibold tracking-wide text-primary") { "Freemon" }
        div(class: "flex items-center gap-2 lg:mt-4 lg:block lg:space-y-2") do
          book_switcher if @books.many?
          year_switcher
        end
      end

      div(class: "flex gap-1 overflow-x-auto px-2 py-3 lg:block lg:px-2 lg:pb-6") do
        year_links if @year
        heading t(".billing")
        item t(".documents"), "file-text", documents_path
        item t(".clients"), "users", clients_path
        item t(".business_profile"), "store", business_profile_path
        heading t(".shared")
        item t(".recurring_expenses"), "repeat", recurring_expenses_path
        item t(".accounts"), "list-tree", accounts_path
        item t(".books"), "library", books_path if @books.any?
        item t(".source_code"), "code", Rails.configuration.x.source_url
        render Components::LanguageSwitcher.new(class: "px-3 py-1.5 lg:mt-3")
        account if @user
      end
    end
  end

  private

  # As FiscalYear.home: this year, else the most recent earlier one, else the latest.
  def home_year
    this_year = FiscalYear.current_year
    @fiscal_years.find { |fiscal_year| fiscal_year.year <= this_year } || @fiscal_years.first
  end

  def year_links
    item t(".home"), "house", fiscal_year_path(@year), exact: true
    item t(".expenses"), "receipt-japanese-yen", fiscal_year_expenses_path(@year)
    item t(".revenues"), "banknote", fiscal_year_revenues_path(@year)

    heading t(".filing")
    item term(:salary_income), "briefcase", @year.salary_income ? fiscal_year_salary_income_path(@year) : new_fiscal_year_salary_income_path(@year)
    item term(:income_deductions), "circle-minus", fiscal_year_deductions_path(@year)
    item t(".tax_summary"), "calculator", tax_summary_fiscal_year_path(@year)
    item t(".tax_reserve"), "piggy-bank", tax_reserve_fiscal_year_path(@year)
    item t(".tax_saving"), "lightbulb", tax_saving_fiscal_year_path(@year)

    heading t(".reports")
    item t(".cashflow"), "chart-column", cashflow_fiscal_year_path(@year)
    item term(:income_statement), "trending-up", income_statement_fiscal_year_path(@year)
    item term(:balance_sheet), "scale", balance_sheet_fiscal_year_path(@year)

    heading t(".bookkeeping")
    item term(:journal), "book-open", fiscal_year_journal_entries_path(@year)
    item term(:general_ledger), "book-text", general_ledger_fiscal_year_path(@year)
    item term(:depreciation), "trending-down", depreciation_fiscal_year_path(@year)
    item term(:depreciable_asset_tax), "landmark", fixed_asset_tax_fiscal_year_path(@year)

    heading t("common.year", year: @year.year)
    item t(".settings"), "settings", edit_fiscal_year_path(@year)
  end

  # Who is signed in, and the way out.
  def account
    heading @user.email_address
    button_to(session_path, method: :delete, class: "#{ITEM} w-full cursor-pointer text-muted hover:bg-sunken hover:text-ink") do
      icon_and_label("log-out", t(".sign_out"))
    end
  end

  def heading(text) = p(class: "#{HEADING} truncate") { text }

  def item(text, icon, href, exact: false)
    current = @current_path == href || (!exact && @current_path.to_s.start_with?("#{href}/"))
    if current
      a(href: href, class: "#{ITEM} bg-primary-soft font-semibold text-primary", aria_current: "page") { icon_and_label(icon, text) }
    else
      a(href: href, class: "#{ITEM} text-muted hover:bg-sunken hover:text-ink") { icon_and_label(icon, text) }
    end
  end

  def icon_and_label(icon, text)
    render Components::Icon.new(icon, class: "h-4 w-4 shrink-0")
    plain text
  end

  # Only for someone with more than one book.
  def book_switcher
    details(class: "relative", id: "book-switcher", data: { controller: "dropdown" }) do
      summary(class: "flex cursor-pointer list-none items-center justify-between gap-2 rounded-md bg-surface px-3 py-1.5 text-sm font-medium text-ink ring-1 ring-inset ring-line-strong hover:bg-sunken [&::-webkit-details-marker]:hidden") do
        span(class: "max-w-32 truncate lg:max-w-none") { @book&.name || t(".books") }
        span(class: "text-xs text-subtle", aria_hidden: "true") { "▾" }
      end
      div(class: "absolute right-0 z-20 mt-2 w-56 rounded-md bg-surface py-1 shadow-lg ring-1 ring-line lg:left-0 lg:right-auto") do
        @books.each do |book|
          if book == @book
            span(class: "block truncate px-4 py-2 text-sm font-semibold text-primary", aria_current: "true") { book.name }
          else
            button_to book.name, switch_book_path(book), class: "block w-full cursor-pointer truncate px-4 py-2 text-left text-sm text-ink hover:bg-sunken"
          end
        end
        div(class: "my-1 border-t border-line")
        a(href: books_path, class: menu_item_classes) { t(".manage_books") }
      end
    end
  end

  def year_switcher
    details(class: "relative", data: { controller: "dropdown" }) do
      summary(class: "flex cursor-pointer list-none items-center justify-between gap-2 rounded-md bg-surface px-3 py-1.5 text-sm font-medium text-ink ring-1 ring-inset ring-line-strong hover:bg-sunken [&::-webkit-details-marker]:hidden") do
        plain(@year ? t("common.year", year: @year.year) : t(".choose_year"))
        span(class: "text-xs text-subtle", aria_hidden: "true") { "▾" }
      end
      div(class: "absolute right-0 z-10 mt-2 w-40 rounded-md bg-surface py-1 shadow-lg ring-1 ring-line lg:left-0 lg:right-auto") do
        @fiscal_years.each do |fiscal_year|
          a(href: fiscal_year_path(fiscal_year), class: menu_item_classes(active: fiscal_year == @year)) { t("common.year", year: fiscal_year.year) }
        end
        div(class: "my-1 border-t border-line") if @fiscal_years.any?
        a(href: fiscal_years_path, class: menu_item_classes) { t(".all_years") }
      end
    end
  end

  def menu_item_classes(active: false)
    active ? "block px-4 py-2 text-sm font-semibold text-primary hover:bg-sunken" : "block px-4 py-2 text-sm text-ink hover:bg-sunken"
  end
end
