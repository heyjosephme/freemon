# frozen_string_literal: true

require "test_helper"

# アカウント設定 (/account): the signed-in person's name, language, password and
# email address. The password and the address each ask for the current
# password; where the instance sends mail (Freemon::Mail) a new address waits
# for the link sent to it.
class AccountSettingsTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  NEW_PASSWORD = "a brand new passphrase"
  NEW_ADDRESS = "hanako@example.com"
  INVALID_LINK = "確認用のリンクが無効か、期限が切れています。アカウント設定からもう一度お試しください。"

  setup do
    @fiscal_year = book.fiscal_years.create!(year: 2099)
    @session = sign_in
  end

  teardown do
    Rails.configuration.x.personal = false
    Rails.configuration.x.demo = false
  end

  # --- the page

  test "the page has a section for the name and language, the password and the address" do
    get account_settings_url

    assert_response :success
    assert_select "h1", text: "アカウント設定"
    assert_select "h2", count: 3
    assert_select "#profile-form[action=?]", account_settings_path do
      assert_select "input[name='user[display_name]'][maxlength='40']:not([value])"
      assert_select "select[name='user[locale]'] option", count: 3
      assert_select "select[name='user[locale]'] option[selected][value=ja]", text: "日本語"
    end
    assert_select "#password-form[action=?]", password_account_settings_path do
      assert_select "input[type=password]", count: 3
      assert_select "input[name=password][minlength='12']"
    end
    assert_select "#email-form[action=?]", email_account_settings_path do
      assert_select "input[name=email_address]:not([value])"
      assert_select "input[name=current_password]"
    end
    assert_select "#current-email-address strong", text: user.email_address
    assert_select "#pending-email-change", count: 0
  end

  test "signed out, the page and its forms lead to sign-in" do
    sign_out

    get account_settings_url
    assert_redirected_to new_session_url
    patch account_settings_url, params: { user: { display_name: "太郎" } }
    assert_redirected_to new_session_url
    patch password_account_settings_url, params: { current_password: PASSWORD, password: NEW_PASSWORD, password_confirmation: NEW_PASSWORD }
    assert_redirected_to new_session_url
    patch email_account_settings_url, params: { email_address: NEW_ADDRESS, current_password: PASSWORD }
    assert_redirected_to new_session_url

    assert_nil user.reload.display_name
    assert user.authenticate(PASSWORD)
    assert_nil user.unconfirmed_email_address
  end

  # --- 表示名 and the language

  test "the display name is optional, trimmed, and cleared by an empty one" do
    patch account_settings_url, params: { user: { display_name: "  山田 太郎 ", locale: "ja" } }
    assert_redirected_to account_settings_url
    assert_equal "山田 太郎", user.reload.display_name
    follow_redirect!
    assert_select "p", text: "アカウント設定を保存しました。"
    assert_select "input[name='user[display_name]'][value=?]", "山田 太郎"

    patch account_settings_url, params: { user: { display_name: " ", locale: "ja" } }
    assert_nil user.reload.display_name
  end

  test "a display name longer than 40 characters is refused, and the sidebar keeps the saved one" do
    user.update!(display_name: "太郎")

    patch account_settings_url, params: { user: { display_name: "あ" * 41, locale: "ja" } }

    assert_response :unprocessable_entity
    assert_select "#profile-form p.text-negative", text: "表示名は40文字以内で入力してください"
    assert_select "#account-menu > summary", text: "太郎"
    assert_equal "太郎", user.reload.display_name

    patch account_settings_url, params: { user: { display_name: "あ" * 40, locale: "ja" } }
    assert_redirected_to account_settings_url
  end

  test "the language is the user's own setting, and the cookie follows as with the switcher" do
    patch account_settings_url, params: { user: { display_name: "", locale: "en" } }

    assert_equal "en", user.reload.locale
    follow_redirect!
    assert_select "html[lang=en]"
    assert_select "h1", text: "Account settings"
    assert_select "p", text: "Your account settings have been saved."
    assert_select "select[name='user[locale]'] option[selected][value=en]"

    delete session_url
    follow_redirect!
    assert_select "html[lang=en]" # the sign-in page keeps their language
  end

  test "a language the app doesn't speak is refused" do
    patch account_settings_url, params: { user: { display_name: "", locale: "fr" } }

    assert_response :unprocessable_entity
    assert_equal "ja", user.reload.locale
  end

  test "the profile form changes nothing else about the user" do
    patch account_settings_url, params: { user: { display_name: "太郎", locale: "ja", email_address: NEW_ADDRESS, password: NEW_PASSWORD,
                                                  unconfirmed_email_address: NEW_ADDRESS, verified_at: "" } }

    user.reload
    assert_equal "太郎", user.display_name
    assert_not_equal NEW_ADDRESS, user.email_address
    assert_nil user.unconfirmed_email_address
    assert user.authenticate(PASSWORD)
    assert user.verified?
  end

  # --- the sidebar

  test "the sidebar shows the display name, or アカウント, and never the address" do
    get fiscal_year_url(@fiscal_year)
    assert_select "#account-menu > summary", text: "アカウント"
    assert_select "#account-menu a[href=?]", account_settings_path, text: "アカウント設定"
    assert_select "nav", text: /#{Regexp.escape(user.email_address)}/, count: 0

    user.update!(display_name: "山田 太郎")
    get fiscal_year_url(@fiscal_year)
    assert_select "#account-menu > summary", text: "山田 太郎"
    assert_select "nav", text: /#{Regexp.escape(user.email_address)}/, count: 0

    get account_settings_url # the one page with the address, and not in its sidebar either
    assert_select "nav", text: /#{Regexp.escape(user.email_address)}/, count: 0
    assert_select "main", text: /#{Regexp.escape(user.email_address)}/
  end

  test "no other page shows the address" do
    [ fiscal_year_url(@fiscal_year), books_url, accounts_url, documents_url, business_profile_url ].each do |url|
      get url
      assert_response :success
      assert_not_includes response.body, user.email_address, url
    end
  end

  # --- the password

  test "a new password needs the current one, ends every other session and keeps this one" do
    elsewhere = user.sessions.create!
    someone_else = create_user.sessions.create!

    patch password_account_settings_url, params: { current_password: PASSWORD, password: NEW_PASSWORD, password_confirmation: NEW_PASSWORD }

    assert_redirected_to account_settings_url
    assert user.reload.authenticate(NEW_PASSWORD)
    assert_equal [ @session ], user.sessions.to_a
    assert_not Session.exists?(elsewhere.id)
    assert Session.exists?(someone_else.id)

    follow_redirect! # still signed in here
    assert_response :success
    assert_select "p", text: "パスワードを変更しました。ほかのブラウザや端末はログアウトされました。"
  end

  test "a wrong or missing current password changes nothing and ends no session" do
    elsewhere = user.sessions.create!

    [ "not the password", "", nil ].each do |current|
      patch password_account_settings_url, params: { current_password: current, password: NEW_PASSWORD, password_confirmation: NEW_PASSWORD }.compact

      assert_response :unprocessable_entity
      assert_select "#password-form p.text-negative", text: "現在のパスワードが正しくありません"
      assert_select "#email-form p.text-negative", count: 0 # the other form that asks for it
    end
    assert user.reload.authenticate(PASSWORD)
    assert Session.exists?(elsewhere.id)
  end

  test "the new password follows sign-up's rules" do
    patch password_account_settings_url, params: { current_password: PASSWORD, password: "short", password_confirmation: "short" }
    assert_response :unprocessable_entity
    assert_select "#password-form p.text-negative", text: "パスワードは12文字以上で入力してください"

    patch password_account_settings_url, params: { current_password: PASSWORD, password: NEW_PASSWORD, password_confirmation: "something else" }
    assert_response :unprocessable_entity
    assert_select "#password-form p.text-negative", text: "確認用のパスワードが一致しません"

    patch password_account_settings_url, params: { current_password: PASSWORD, password: "あ" * 25, password_confirmation: "あ" * 25 }
    assert_response :unprocessable_entity
    assert_select "#password-form p.text-negative", text: "パスワードが長すぎます（72バイトまで）"

    patch password_account_settings_url, params: { current_password: PASSWORD, password: "", password_confirmation: "" }
    assert_response :unprocessable_entity
    assert_select "#password-form p.text-negative", text: "パスワードを入力してください"

    assert user.reload.authenticate(PASSWORD)
  end

  # --- the address, without mail

  test "without mail the address changes at once, for the current password" do
    patch email_account_settings_url, params: { email_address: " Hanako@Example.com ", current_password: PASSWORD }

    assert_redirected_to account_settings_url
    assert_no_enqueued_emails
    user.reload
    assert_equal NEW_ADDRESS, user.email_address
    assert_nil user.unconfirmed_email_address
    assert_not user.verified? # nobody checked it; asked for if mail is ever switched on
    follow_redirect!
    assert_select "p", text: "メールアドレスを変更しました。"
    assert_select "#current-email-address strong", text: NEW_ADDRESS

    sign_out
    post session_url, params: { email_address: NEW_ADDRESS, password: PASSWORD }
    assert_redirected_to root_url
  end

  test "without mail a wrong password, a malformed address and the same address are refused on the form" do
    address = user.email_address

    patch email_account_settings_url, params: { email_address: NEW_ADDRESS, current_password: "not the password" }
    assert_response :unprocessable_entity
    assert_select "#email-form p.text-negative", text: "現在のパスワードが正しくありません"
    assert_select "#password-form p.text-negative", count: 0
    assert_select "#email-form input[name=email_address][value=?]", NEW_ADDRESS # what was typed is kept

    patch email_account_settings_url, params: { email_address: "hanako", current_password: PASSWORD }
    assert_response :unprocessable_entity
    assert_select "#email-form p.text-negative", text: "メールアドレスの形式が正しくありません"

    patch email_account_settings_url, params: { email_address: "", current_password: PASSWORD }
    assert_response :unprocessable_entity

    patch email_account_settings_url, params: { email_address: address.upcase, current_password: PASSWORD }
    assert_response :unprocessable_entity
    assert_select "#email-form p.text-negative", text: "現在のメールアドレスと同じです"

    assert_equal address, user.reload.email_address
    assert_nil user.unconfirmed_email_address
    assert user.verified?
  end

  test "without mail an address that is someone else's is refused without a reason" do
    create_user(email_address: NEW_ADDRESS)
    address = user.email_address

    patch email_account_settings_url, params: { email_address: NEW_ADDRESS, current_password: PASSWORD }

    assert_redirected_to account_settings_url
    follow_redirect!
    assert_select "p", text: "メールアドレスを変更できませんでした。入力内容を確かめて、もう一度お試しください。"
    assert_no_match(/使えません|登録/, css_select("main").text)
    assert_equal address, user.reload.email_address
    assert_nil user.unconfirmed_email_address
    assert user.verified?
  end

  # --- the address, with mail

  test "with mail the new address waits: a link goes to it, a notice to the old one, and sign-in stays with the old one" do
    turn_mail_on
    address = user.email_address

    patch email_account_settings_url, params: { email_address: NEW_ADDRESS, current_password: PASSWORD }

    assert_redirected_to account_settings_url
    user.reload
    assert_equal address, user.email_address
    assert_equal NEW_ADDRESS, user.unconfirmed_email_address
    assert_enqueued_emails 2
    assert_enqueued_email_with AccountMailer, :confirm_email_change, args: [ user ]
    assert_enqueued_email_with AccountMailer, :email_change_requested, args: [ user ]

    follow_redirect!
    assert_select "p", text: "#{NEW_ADDRESS} 宛にメールを送りました。メールに書かれたリンクを開くと、変更が完了します。"
    assert_select "#current-email-address strong", text: address
    assert_select "#pending-email-change p", text: /#{Regexp.escape(NEW_ADDRESS)} への変更は確認待ちです/

    sign_out
    post session_url, params: { email_address: NEW_ADDRESS, password: PASSWORD }
    assert_redirected_to new_session_url(email_address: NEW_ADDRESS) # not yet
    post session_url, params: { email_address: address, password: PASSWORD }
    assert_redirected_to root_url
  end

  test "with mail a wrong password or a malformed address sends nothing" do
    turn_mail_on

    patch email_account_settings_url, params: { email_address: NEW_ADDRESS, current_password: "not the password" }
    assert_response :unprocessable_entity
    patch email_account_settings_url, params: { email_address: "hanako", current_password: PASSWORD }
    assert_response :unprocessable_entity
    patch email_account_settings_url, params: { email_address: user.email_address, current_password: PASSWORD }
    assert_response :unprocessable_entity

    assert_no_enqueued_emails
    assert_nil user.reload.unconfirmed_email_address
  end

  test "opening the link changes nothing; its button changes the address" do
    turn_mail_on
    address = user.email_address
    token = request_change

    get email_change_url(token)
    assert_response :success
    assert_select "nav", count: 0
    assert_select "p", text: "アカウントのメールアドレスを #{NEW_ADDRESS} に変更します。"
    assert_select "form[action=?][method=post] input[type=submit][value=?]", email_change_path(token), "このアドレスに変更する"
    assert_equal [ address, NEW_ADDRESS ], user.reload.values_at(:email_address, :unconfirmed_email_address)

    post email_change_url(token)
    assert_redirected_to account_settings_url # signed in here
    user.reload
    assert_equal NEW_ADDRESS, user.email_address
    assert_nil user.unconfirmed_email_address
    assert_equal [ @session ], user.sessions.to_a # nobody is signed out by it
    follow_redirect!
    assert_select "p", text: "メールアドレスを変更しました。今後は新しいアドレスでログインしてください。"
    assert_select "#pending-email-change", count: 0

    sign_out
    post session_url, params: { email_address: address, password: PASSWORD }
    assert_redirected_to new_session_url(email_address: address)
    post session_url, params: { email_address: NEW_ADDRESS, password: PASSWORD }
    assert_redirected_to root_url
  end

  test "the link works in a browser that isn't signed in, and signs nobody in" do
    turn_mail_on
    token = request_change
    sign_out

    get email_change_url(token)
    assert_response :success

    post email_change_url(token)
    assert_redirected_to new_session_url(email_address: NEW_ADDRESS)
    assert_equal NEW_ADDRESS, user.reload.email_address
    assert_equal 1, Session.count
    follow_redirect!
    assert_select "p", text: "メールアドレスを変更しました。今後は新しいアドレスでログインしてください。"
  end

  test "confirming a new address verifies a user who never was" do
    turn_mail_on
    user.update!(verified_at: nil) # signed up before mail was switched on
    token = request_change

    post email_change_url(token)

    assert user.reload.verified?
  end

  test "a link is good for a day, once, and a made-up one for nothing: all with the same answer" do
    turn_mail_on
    address = user.email_address
    token = request_change

    travel 24.hours + 1.minute do
      [ :get, :post ].each do |verb|
        public_send(verb, email_change_url(token))
        assert_redirected_to account_settings_url
        assert_equal INVALID_LINK, flash[:alert]
      end
    end
    assert_equal [ address, NEW_ADDRESS ], user.reload.values_at(:email_address, :unconfirmed_email_address)

    [ :get, :post ].each do |verb|
      public_send(verb, email_change_url("made-up"))
      assert_redirected_to account_settings_url
      assert_equal INVALID_LINK, flash[:alert]
    end

    travel 23.hours do
      post email_change_url(token)
      assert_equal NEW_ADDRESS, user.reload.email_address

      [ :get, :post ].each do |verb| # used
        public_send(verb, email_change_url(token))
        assert_redirected_to account_settings_url
        assert_equal INVALID_LINK, flash[:alert]
      end
    end
    assert_equal NEW_ADDRESS, user.reload.email_address

    sign_out
    get email_change_url(token)
    assert_redirected_to new_session_url
    follow_redirect!
    assert_select "p", text: INVALID_LINK
  end

  test "asking for another address replaces the pending one, and the first link dies" do
    turn_mail_on
    address = user.email_address
    first = request_change
    second = request_change("second@example.com")

    post email_change_url(first)
    assert_equal INVALID_LINK, flash[:alert]
    assert_equal [ address, "second@example.com" ], user.reload.values_at(:email_address, :unconfirmed_email_address)

    post email_change_url(second)
    assert_equal "second@example.com", user.reload.email_address
  end

  test "a pending change can be cancelled, and its link dies" do
    turn_mail_on
    address = user.email_address
    token = request_change

    get account_settings_url
    assert_select "#pending-email-change form[action=?] input[name=_method][value=delete]", email_account_settings_path
    delete email_account_settings_url

    assert_redirected_to account_settings_url
    assert_nil user.reload.unconfirmed_email_address
    follow_redirect!
    assert_select "p", text: "メールアドレスの変更を取り消しました。"
    assert_select "#pending-email-change", count: 0

    post email_change_url(token)
    assert_equal INVALID_LINK, flash[:alert]
    assert_equal address, user.reload.email_address
  end

  test "an address that is someone else's gets the same answer; its owner gets a notice and no link is sent" do
    turn_mail_on
    other = create_user(email_address: "taken@example.com")
    other.update!(locale: "en")
    address = user.email_address

    answers = [ "taken@example.com", "free@example.com" ].map do |new_address|
      user.update_columns(unconfirmed_email_address: nil)
      mails = capture_emails do
        patch email_account_settings_url, params: { email_address: new_address, current_password: PASSWORD }
      end
      redirect = [ response.status, response.location ]
      cookie_sizes = Array(response.headers["set-cookie"]).join("\n").split("\n").map { |cookie| CGI.unescape(cookie).bytesize }
      follow_redirect!
      page = response.body.gsub(/name="authenticity_token" value="[^"]+"/, "").gsub(new_address, "ADDRESS")

      # What the person asking can see, and then what was sent.
      [ [ redirect, cookie_sizes, response.status, page, user.reload.unconfirmed_email_address == new_address ], mails ]
    end
    (taken, taken_mails), (free, free_mails) = answers

    assert_equal free, taken
    assert_includes taken.fourth, "ADDRESS" # the pending change, shown as for any address
    assert_equal [ [ "free@example.com" ], [ address ] ], free_mails.map(&:to)
    assert_equal [ "Freemon メールアドレスの変更の確認", "Freemon メールアドレスの変更が申し込まれました" ], free_mails.map(&:subject)

    # The owner of the address is told, in their language; the old address gets its usual notice.
    assert_equal [ [ "taken@example.com" ], [ address ] ], taken_mails.map(&:to)
    assert_equal [ "Someone tried to use your email address on another Freemon account",
                   "Freemon メールアドレスの変更が申し込まれました" ], taken_mails.map(&:subject)
    assert_equal free_mails.second.text_part.body.decoded.sub("free@", "taken@"), taken_mails.second.text_part.body.decoded

    # No link that confirms anything reaches the address, and nothing about who asked.
    notice = taken_mails.first
    [ notice.text_part, notice.html_part ].each do |part|
      assert_no_match %r{/account/email/|https?://}, part.body.decoded
      assert_not_includes part.body.decoded, address
      assert_includes part.body.decoded, "Nothing about your account has changed."
    end

    # A link was never sent; were one made anyway, it would fail at the button like any dead link.
    token = request_change("taken@example.com")
    get email_change_url(token) # the page with the button, as for any address
    assert_response :success

    post email_change_url(token)
    assert_redirected_to account_settings_url
    assert_equal INVALID_LINK, flash[:alert]
    assert_equal [ address, nil ], user.reload.values_at(:email_address, :unconfirmed_email_address)
    assert_equal "taken@example.com", other.reload.email_address
    assert_nil other.unconfirmed_email_address

    get email_change_url(token) # and the link is spent
    assert_equal INVALID_LINK, flash[:alert]
  end

  test "an address registered by someone else while the change waited fails the same way" do
    turn_mail_on
    token = request_change
    create_user(email_address: NEW_ADDRESS)

    post email_change_url(token)

    assert_equal INVALID_LINK, flash[:alert]
    assert_not_equal NEW_ADDRESS, user.reload.email_address
  end

  test "without mail the link's pages lead back to sign-in and change nothing" do
    user.update!(unconfirmed_email_address: NEW_ADDRESS)
    token = user.generate_token_for(:email_change)
    sign_out

    [ :get, :post ].each do |verb|
      public_send(verb, email_change_url(token))
      assert_redirected_to new_session_url
    end
    assert_not_equal NEW_ADDRESS, user.reload.email_address

    sign_in
    get account_settings_url # and the page doesn't speak of a change nobody can confirm
    assert_select "#pending-email-change", count: 0
  end

  # --- the personal instance: nobody signs in, so no password and no address

  test "personal: the page has the name and the language only" do
    Rails.configuration.x.personal = true

    get account_settings_url

    assert_response :success
    assert_select "#profile-form"
    assert_select "#password-form", count: 0
    assert_select "#email-form", count: 0
    assert_not_includes response.body, user.email_address

    patch account_settings_url, params: { user: { display_name: "太郎", locale: "en" } }
    assert_redirected_to account_settings_url
    assert_equal [ "太郎", "en" ], user.reload.values_at(:display_name, :locale)
    follow_redirect!
    assert_select "html[lang=en]"
    assert_select "#account-menu > summary", text: "太郎"
  end

  test "personal: there is no changing the password or the address" do
    Rails.configuration.x.personal = true
    address = user.email_address

    patch password_account_settings_url, params: { current_password: PASSWORD, password: NEW_PASSWORD, password_confirmation: NEW_PASSWORD }
    assert_response :not_found
    patch email_account_settings_url, params: { email_address: NEW_ADDRESS, current_password: PASSWORD }
    assert_response :not_found
    delete email_account_settings_url
    assert_response :not_found

    assert user.reload.authenticate(PASSWORD)
    assert_equal [ address, nil ], user.values_at(:email_address, :unconfirmed_email_address)
  end

  # --- the demo: one user for everybody, and no account page

  test "demo: the page and its actions are a 404, and the menu doesn't link to it" do
    Rails.configuration.x.demo = true
    Freemon::Demo.seed
    demo_user = Freemon::Demo.book.user

    get account_settings_url
    assert_response :not_found
    patch account_settings_url, params: { user: { display_name: "太郎", locale: "en" } }
    assert_response :not_found
    patch password_account_settings_url, params: { current_password: PASSWORD, password: NEW_PASSWORD, password_confirmation: NEW_PASSWORD }
    assert_response :not_found
    patch email_account_settings_url, params: { email_address: NEW_ADDRESS, current_password: PASSWORD }
    assert_response :not_found
    delete email_account_settings_url
    assert_response :not_found
    assert_equal [ nil, "ja", nil ], demo_user.reload.values_at(:display_name, :locale, :unconfirmed_email_address)

    get root_url
    follow_redirect!
    assert_select "#account-menu > summary", text: "その他"
    assert_select "a[href=?]", account_settings_path, count: 0
    assert_not_includes response.body, demo_user.email_address
  end

  # --- in English

  test "the page and its messages read in English" do
    user.update!(locale: "en")

    get account_settings_url
    assert_select "h1", text: "Account settings"
    assert_equal [ "Profile", "Password", "Email address" ], css_select("h2").map(&:text)
    assert_select "#account-menu > summary", text: "Account"
    assert_no_match(/[\p{Hiragana}\p{Katakana}]/, css_select("main").text)

    patch password_account_settings_url, params: { current_password: "wrong", password: "short", password_confirmation: "short" }
    assert_equal [ "The current password is incorrect", "The password must be at least 12 characters" ], css_select("#password-form p.text-negative").map(&:text)

    patch email_account_settings_url, params: { email_address: user.email_address, current_password: PASSWORD }
    assert_select "#email-form p.text-negative", text: "This is already your email address"
  end

  private

  # Asks for a change as the page does, and returns the token of the link sent.
  def request_change(new_address = NEW_ADDRESS)
    patch email_account_settings_url, params: { email_address: new_address, current_password: PASSWORD }
    assert_redirected_to account_settings_url
    user.reload.generate_token_for(:email_change)
  end
end
