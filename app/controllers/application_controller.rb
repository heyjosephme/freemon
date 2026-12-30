class ApplicationController < ActionController::Base
  include Localization # first: everything after it answers in the request's language
  include Authentication

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  # The public demo takes writes from anyone, so slow down scripted ones.
  rate_limit to: 60, within: 1.minute, store: Freemon::RateLimit,
             if: -> { Freemon::Demo.enabled? && !request.get? && !own_rate_limit? }

  # Every form is sent with the book its page was showing (application.js adds
  # `_book`). If the session has moved to another book since, in another tab,
  # the form is not acted on: its records would land in the wrong book.
  before_action :refuse_form_from_another_book

  # Whatever this request changes in the books is recorded as this person's
  # (LedgerHistory). After Authentication's callbacks, which find them.
  around_action :name_ledger_actor

  helper_method :navbar_fiscal_years, :navbar_books

  private

  PrintIdentity = Data.define(:names, :book_name)

  # Whose books a printed page says they are: the 屋号 and 氏名 of 事業者情報 when they are saved,
  # otherwise the book's name; and the book's name as well for someone who has several books.
  def print_identity
    names = Current.book.business_profile&.names.presence
    PrintIdentity.new(names: names || [ Current.book.name ], book_name: (Current.book.name if names && navbar_books.size > 1))
  end

  def name_ledger_actor
    LedgerHistory.actor = Current.user
    yield
  ensure
    LedgerHistory.actor = nil
  end

  def refuse_form_from_another_book
    return if request.get? || request.head? || Current.book.nil? || Freemon::Mode.demo? # the demo has one book
    return if params[:_book].blank? || params[:_book].to_s == Current.book.id.to_s

    redirect_to root_path, status: :see_other,
                           alert: t("flash.application.book_switched_elsewhere", book: Current.book.name)
  end

  # The signed-in user's books, for the sidebar's switcher. One book, or the
  # demo's shared one, needs no switcher.
  def navbar_books
    @navbar_books ||= Current.session ? Current.user.books.order(:id).to_a : []
  end

  # For an action with a rate limit of its own (the document preview), so a
  # read-only POST doesn't use up the demo's allowance for writes.
  def own_rate_limit? = false

  # The current book's years, for the sidebar's menu. Nothing before signing in.
  def navbar_fiscal_years
    @navbar_fiscal_years ||= Current.book ? Current.book.fiscal_years.order(year: :desc).to_a : []
  end
end
