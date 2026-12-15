# frozen_string_literal: true

require "test_helper"
require "support/book_world"

# Every page, in every language. A book with one of everything in it
# (BookWorld) is opened route by route, straight from the route table, so a
# new page is covered the day its route is drawn. A page that asks for a
# translation its language doesn't have fails here.
class LocalePagesTest < ActionDispatch::IntegrationTest
  SIGNED_OUT = %w[sessions#new passwords#new passwords#edit registrations#new
                  email_verifications#show email_verifications#confirm email_changes#show].freeze
  # Files, not pages.
  FILES = %w[expense_receipts#show revenue_invoices#show documents#pdf].freeze

  PAGES = Rails.application.routes.routes.filter_map do |route|
    controller, action = route.defaults.values_at(:controller, :action)
    next unless controller && route.verb == "GET" && !controller.start_with?("rails/", "turbo/")

    { name: "#{controller}##{action}", controller:, action:, parts: route.required_parts }
  end.uniq.freeze

  setup { @world = BookWorld.new(self, marker: "自分") }

  I18n.available_locales.each do |locale|
    test "every page of a book renders in #{locale}" do
      @world.user.update!(locale: locale.to_s)
      sign_in @world.user

      travel_to Time.zone.local(BookWorld::YEAR, 6, 15) do
        problems = PAGES.reject { |page| SIGNED_OUT.include?(page[:name]) || FILES.include?(page[:name]) }.filter_map do |page|
          params = page[:parts].to_h { |part| [ part, @world.record_for(page[:controller], part).id ] }
          get Rails.application.routes.url_for(controller: page[:controller], action: page[:action], only_path: true, **params)
          follow_redirect! if response.redirect? # `/` leads to the home year
          problem_with(page[:name], locale)
        end

        assert_empty problems
      end
    end

    test "the pages before signing in render in #{locale}" do
      turn_mail_on # passwords#edit and the email_verifications pages only exist with mail
      patch locale_url, params: { locale: locale.to_s }
      waiting = create_user(verified: false)
      post session_url, params: { email_address: waiting.email_address, password: PASSWORD } # email_verifications#show is theirs
      moving = create_user.tap { |user| user.update!(unconfirmed_email_address: "new-address@example.com") }

      problems = PAGES.select { |page| SIGNED_OUT.include?(page[:name]) }.filter_map do |page|
        # The only part is a :token: passwords#edit's, the verification link's, or that of a change of address.
        token = case page[:controller]
        when "passwords" then @world.user.password_reset_token
        when "email_changes" then moving.generate_token_for(:email_change)
        else waiting.generate_token_for(:email_verification)
        end
        params = page[:parts].to_h { |part| [ part, token ] }
        get Rails.application.routes.url_for(controller: page[:controller], action: page[:action], only_path: true, **params)
        problem_with(page[:name], locale)
      end

      assert_empty problems

      Rails.configuration.x.mail = false # パスワードの再設定 without mail: ask the administrator
      get new_password_url
      assert_nil problem_with("passwords#new without mail", locale)
      assert_select "p", text: I18n.t("views.passwords.new.ask_administrator", locale: locale)
    end
  end

  test "the list of pages is the route table's" do
    assert_operator PAGES.size, :>, 40
    assert_empty SIGNED_OUT + FILES - PAGES.map { |page| page[:name] }
  end

  private

  def problem_with(name, locale)
    if !response.successful?
      "#{name} answered #{response.status} in #{locale}"
    elsif css_select("html").first["lang"] != locale.to_s
      "#{name} says lang=#{css_select("html").first["lang"]} in #{locale}"
    elsif response.body.match?(/translation[ _]missing/i)
      "#{name} has a missing translation in #{locale}: #{response.body[/[^<>]*translation[ _]missing[^<>]*/i]}"
    end
  end
end
