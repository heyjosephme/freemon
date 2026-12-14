class ApplicationController < ActionController::Base
  include Authentication

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  # The public demo takes writes from anyone, so slow down scripted ones.
  rate_limit to: 60, within: 1.minute, store: Freemon::RateLimit,
             if: -> { Freemon::Demo.enabled? && !request.get? && !own_rate_limit? }

  helper_method :navbar_fiscal_years

  private

  # For an action with a rate limit of its own (the document preview), so a
  # read-only POST doesn't use up the demo's allowance for writes.
  def own_rate_limit? = false

  # The current book's years, for the sidebar's menu. Nothing before signing in.
  def navbar_fiscal_years
    @navbar_fiscal_years ||= Current.book ? Current.book.fiscal_years.order(year: :desc).to_a : []
  end
end
