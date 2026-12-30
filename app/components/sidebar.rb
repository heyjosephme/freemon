# frozen_string_literal: true

# The app's navigation: a column down the left on wide screens, a bar across the
# top (links in one scrolling row) on narrow ones. ホーム, 経費, 売上 and
# 請求書・領収書 are always there; the rest is in groups that are closed until
# asked for, and the account menu is at the foot. Everything but 請求書・領収書
# (with 取引先), 定期経費 and the book's 設定 (事業者情報, 勘定科目, 帳簿) belongs
# to a fiscal year, so the links point into the year being viewed, or the home
# year on pages that have none.
class Components::Sidebar < Components::Base
  # One scrolling row on narrow screens; in the column a long label ("Income
  # statement (損益計算書)") wraps instead of being cut off.
  ITEM = "flex items-center gap-2.5 whitespace-nowrap rounded-md px-3 py-1.5 text-sm lg:whitespace-normal lg:leading-snug"
  # A group of links under a heading that opens and closes it. In the top bar
  # the heading sits in the row and its links open beside it.
  GROUP = "group flex shrink-0 items-center gap-1 lg:block"
  GROUP_HEADING = "flex cursor-pointer list-none items-center justify-between gap-1.5 whitespace-nowrap rounded-md px-3 py-1.5 text-xs font-medium text-subtle hover:bg-sunken hover:text-ink lg:mt-1 [&::-webkit-details-marker]:hidden"
  MENU_ITEM = "flex w-full items-center gap-2.5 px-4 py-2 text-left text-sm text-ink hover:bg-sunken"

  # `fiscal_years` are the current book's, newest first. `books` are the
  # signed-in user's, for the switcher that appears once there are two; none
  # in the demo. `user` is whose account the menu at the foot is (nil in the
  # demo, where nobody has one), and `sign_out` whether they signed in with a
  # password, which the owner of a personal instance didn't.
  def initialize(fiscal_years: [], active_fiscal_year: nil, current_path: nil, book: nil, books: [], user: nil, sign_out: false)
    @user = user
    @sign_out = sign_out
    @book = book
    @books = books
    @fiscal_years = fiscal_years
    @active = active_fiscal_year if active_fiscal_year&.persisted?
    @year = @active || home_year
    @current_path = current_path
  end

  def view_template
    nav(class: "print:hidden flex flex-wrap items-center border-b border-line bg-surface lg:sticky lg:top-0 lg:h-screen lg:w-56 lg:shrink-0 lg:flex-col lg:flex-nowrap lg:items-stretch lg:border-b-0 lg:border-r") do
      div(class: "flex min-w-0 flex-1 items-center justify-between gap-4 px-4 pt-4 lg:block lg:flex-none lg:px-5 lg:pt-6") do
        a(href: root_path, class: "font-display text-2xl font-semibold tracking-wide text-primary") { "Freemon" }
        div(class: "flex items-center gap-2 lg:mt-4 lg:block lg:space-y-2") do
          book_switcher if @books.many?
          year_switcher
        end
      end

      # Last in the top bar (under the header row), the middle of the column.
      div(class: "order-last flex w-full gap-1 overflow-x-auto px-2 py-3 lg:order-none lg:block lg:min-h-0 lg:flex-1 lg:overflow-y-auto") do
        if @year
          item t(".home"), "house", fiscal_year_path(@year), exact: true
          item t(".expenses"), "receipt-japanese-yen", fiscal_year_expenses_path(@year)
          item t(".revenues"), "banknote", fiscal_year_revenues_path(@year)
        end
        item t(".documents"), "file-text", documents_path
        year_groups if @year
        group t(".billing"), [
          [ t(".clients"), "users", clients_path ]
        ]
        group t(".shared"), [
          [ t(".recurring_expenses"), "repeat", recurring_expenses_path ]
        ]
        # The book's own settings; a year's are under that year.
        group t(".settings"), [
          [ t(".business_profile"), "store", business_profile_path ],
          [ t(".accounts"), "list-tree", accounts_path ],
          ([ t(".books"), "library", books_path ] if @books.any?)
        ]
      end

      account_menu
    end
  end

  private

  # As FiscalYear.home: this year, else the most recent earlier one, else the latest.
  def home_year
    this_year = FiscalYear.current_year
    @fiscal_years.find { |fiscal_year| fiscal_year.year <= this_year } || @fiscal_years.first
  end

  def year_groups
    group t(".filing"), [
      [ term(:salary_income), "briefcase", @year.salary_income ? fiscal_year_salary_income_path(@year) : new_fiscal_year_salary_income_path(@year) ],
      [ term(:income_deductions), "circle-minus", fiscal_year_deductions_path(@year) ],
      [ t(".tax_summary"), "calculator", tax_summary_fiscal_year_path(@year) ],
      [ t(".tax_reserve"), "piggy-bank", tax_reserve_fiscal_year_path(@year) ],
      [ t(".tax_saving"), "lightbulb", tax_saving_fiscal_year_path(@year) ]
    ]
    group t(".reports"), [
      [ t(".cashflow"), "chart-column", cashflow_fiscal_year_path(@year) ],
      [ term(:income_statement), "trending-up", income_statement_fiscal_year_path(@year) ],
      [ term(:balance_sheet), "scale", balance_sheet_fiscal_year_path(@year) ]
    ]
    group t(".bookkeeping"), [
      [ term(:journal), "book-open", fiscal_year_journal_entries_path(@year) ],
      [ term(:general_ledger), "book-text", general_ledger_fiscal_year_path(@year) ],
      [ term(:depreciation), "trending-down", depreciation_fiscal_year_path(@year) ],
      [ term(:depreciable_asset_tax), "landmark", fixed_asset_tax_fiscal_year_path(@year) ]
    ]
    group t("common.year", year: @year.year), [
      [ t(".settings"), "settings", edit_fiscal_year_path(@year) ],
      [ t(".export"), "download", fiscal_year_export_path(@year) ]
    ]
  end

  # Closed unless the page being shown is one of its links. Nothing remembers
  # what was opened by hand: the next page starts from this rule again.
  def group(title, links)
    links = links.compact
    details(class: GROUP, open: links.any? { |_text, _icon, href| current?(href) }) do
      summary(class: GROUP_HEADING) do
        span(class: "truncate") { title }
        render Components::Icon.new("chevron-right", class: "h-3 w-3 shrink-0 transition-transform group-open:rotate-90")
      end
      div(class: "flex gap-1 lg:block") do
        links.each { |text, icon, href| item text, icon, href }
      end
    end
  end

  # Everything that isn't the books: the language, the source, the way out.
  # Under its owner's 表示名, or アカウント when they haven't given one (never
  # their address, which only the account page shows), or その他 in the demo,
  # where there is no account. At the foot of
  # the column it opens upward; in the top bar it is an icon beside the
  # switchers and opens downward.
  def account_menu
    details(class: "relative pr-4 pt-4 lg:border-t lg:border-line lg:p-2", id: "account-menu", data: { controller: "dropdown" }) do
      summary(class: "flex cursor-pointer list-none items-center gap-2.5 rounded-md px-2 py-1.5 text-sm text-muted hover:bg-sunken hover:text-ink lg:px-3 [&::-webkit-details-marker]:hidden") do
        render Components::Icon.new(@user ? "circle-user" : "ellipsis", class: "h-5 w-5 shrink-0 lg:h-4 lg:w-4")
        span(class: "sr-only lg:not-sr-only lg:min-w-0 lg:flex-1 lg:truncate") { @user ? @user.display_name || t(".account") : t(".more") }
        render Components::Icon.new("chevrons-up-down", class: "hidden h-3.5 w-3.5 shrink-0 text-subtle lg:block")
      end
      div(class: "absolute right-4 top-full z-20 mt-2 w-56 rounded-md bg-surface py-1 shadow-lg ring-1 ring-line lg:bottom-full lg:left-2 lg:right-auto lg:top-auto lg:mt-0 lg:w-52") do
        a(href: account_settings_path, class: MENU_ITEM) { icon_and_label("settings", t(".account_settings")) } if @user
        language_menu
        a(href: manuals_path, class: MENU_ITEM) { icon_and_label("book-text", t(".manual")) }
        a(href: Rails.configuration.x.source_url, class: MENU_ITEM) { icon_and_label("code", t(".source_code")) }
        if @sign_out
          div(class: "my-1 border-t border-line")
          button_to(session_path, method: :delete, class: "#{MENU_ITEM} cursor-pointer") { icon_and_label("log-out", t(".sign_out")) }
        end
      end
    end
  end

  # 言語, with the one in use beside it; the choices are LanguageSwitcher's form.
  def language_menu
    details(class: "group") do
      summary(class: "#{MENU_ITEM} cursor-pointer list-none [&::-webkit-details-marker]:hidden") do
        render Components::Icon.new("languages", class: "h-4 w-4 shrink-0")
        span(class: "flex-1") { t(".language") }
        span(class: "text-xs text-subtle", lang: I18n.locale.to_s) { Freemon::Locale.choices.to_h.fetch(I18n.locale.to_s) }
        render Components::Icon.new("chevron-right", class: "h-3 w-3 shrink-0 text-subtle transition-transform group-open:rotate-90")
      end
      render Components::LanguageSwitcher.new(menu: true)
    end
  end

  def item(text, icon, href, exact: false)
    if current?(href, exact: exact)
      a(href: href, class: "#{ITEM} bg-primary-soft font-semibold text-primary", aria_current: "page") { icon_and_label(icon, text) }
    else
      a(href: href, class: "#{ITEM} text-muted hover:bg-sunken hover:text-ink") { icon_and_label(icon, text) }
    end
  end

  def current?(href, exact: false)
    @current_path == href || (!exact && @current_path.to_s.start_with?("#{href}/"))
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
    details(class: "relative", id: "year-switcher", data: { controller: "dropdown" }) do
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
