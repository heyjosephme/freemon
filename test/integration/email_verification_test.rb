# frozen_string_literal: true

require "test_helper"

# An instance that sends mail (Freemon::Mail) confirms every address before it
# lets its owner in. The instance without mail is in SignUpTest and
# PasswordResetTest, and at the end here.
class EmailVerificationTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  NEW = { email_address: "hanako@example.com", password: PASSWORD, password_confirmation: PASSWORD }.freeze
  CHECK_YOUR_INBOX = "hanako@example.com 宛にメールを送りました。メールに書かれたリンクを開いて、手続きを進めてください。"

  # Counts the passwords hashed while a block runs (has_secure_password and
  # anything else go through BCrypt::Password.create).
  module HashCounter
    mattr_accessor :hashes

    def create(...)
      HashCounter.hashes += 1 if HashCounter.hashes
      super
    end

    def self.counting
      self.hashes = 0
      yield
      hashes
    ensure
      self.hashes = nil
    end
  end
  BCrypt::Password.singleton_class.prepend(HashCounter)

  setup { turn_mail_on }

  # --- sign-up

  test "signing up makes an unverified user and nothing else, signs nobody in and sends the link" do
    travel_to Time.zone.local(2031, 5, 10) do
      assert_difference -> { User.count } => 1, -> { Book.count } => 0, -> { Account.count } => 0, -> { FiscalYear.count } => 0 do
        post sign_up_url, params: NEW
      end
      new_user = User.find_by!(email_address: "hanako@example.com")

      assert_not new_user.verified?
      assert_empty new_user.books # their book comes with the verification
      assert_empty Session.all
      assert_enqueued_email_with RegistrationsMailer, :verify, args: [ new_user ]

      assert_redirected_to email_verification_url
      follow_redirect!
      assert_response :success
      assert_select "h1", text: "メールを確認してください"
      assert_select "p", text: CHECK_YOUR_INBOX
      assert_select "nav", count: 0

      get root_url
      assert_redirected_to new_session_url # still outside
    end
  end

  test "an address that is registered gets the same answer, and a note in its inbox instead of a link" do
    registered = create_user(email_address: "hanako@example.com")

    answers = []
    [ "hanako@example.com", "nobody@example.com" ].each do |email_address|
      open_session do |browser|
        browser.post sign_up_url, params: NEW.merge(email_address: email_address)
        redirect = [ browser.response.status, browser.response.location ]
        # The session cookie is encrypted; its length (before escaping, which varies) is all anyone can read of it.
        cookie_sizes = Array(browser.response.headers["set-cookie"]).join("\n").split("\n").map { |cookie| CGI.unescape(cookie).bytesize }
        browser.follow_redirect!
        page = browser.response.body.gsub(/name="authenticity_token" value="[^"]+"/, "").gsub(/(hanako|nobody)@example\.com/, "ADDRESS")

        answers << [ redirect, cookie_sizes, browser.response.status, page ]
      end
    end

    assert_equal answers.first, answers.second
    assert_includes answers.first.last, "メールを確認してください"
    assert_operator answers.first.second.size, :>=, 1
    assert_enqueued_emails 2
    assert_enqueued_email_with RegistrationsMailer, :already_registered, args: [ registered ]
    assert_enqueued_email_with RegistrationsMailer, :verify, args: [ User.find_by!(email_address: "nobody@example.com") ]
    assert_empty Session.all
  end

  # Not by the clock: the same kinds of work, so neither answer is the slower one.
  test "a new and a registered address cost sign-up the same work" do
    create_user(email_address: "hanako@example.com")

    work = [ "hanako@example.com", "nobody@example.com" ].map do |email_address|
      queries = []
      record = ->(*, payload) { queries << payload[:sql][/\A(\w+)(?:.*?\b(?:FROM|INTO|UPDATE)\s+"(\w+)")?/mi, 0].gsub(/\s+/, " ") unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }

      mails_before = enqueued_jobs.size
      hashes = HashCounter.counting do
        ActiveSupport::Notifications.subscribed(record, "sql.active_record") do
          post sign_up_url, params: NEW.merge(email_address: email_address)
        end
      end
      mails = enqueued_jobs.size - mails_before
      assert_redirected_to email_verification_url

      { password_hashes: hashes, mails_queued: mails, queries: queries.size, tables: queries.map { |sql| sql[/"(\w+)"/, 1] }.uniq,
        writes_outside_users: queries.grep(/\A(INSERT|UPDATE|DELETE)/i).reject { |sql| sql.include?(%("users")) } }
    end
    registered, new_address = work

    assert_equal 1, registered[:password_hashes]
    assert_equal 1, new_address[:password_hashes]
    assert_equal [ 1, 1 ], work.map { |branch| branch[:mails_queued] }
    assert_equal [ [ "users" ], [ "users" ] ], work.map { |branch| branch[:tables] } # no book, accounts or year for either
    assert_equal [ [], [] ], work.map { |branch| branch[:writes_outside_users] }
    assert_equal registered[:queries], new_address[:queries] # the uniqueness check, then one more: a SELECT or an INSERT
  end

  test "signing up again for an address that hasn't been verified changes nothing about it" do
    post sign_up_url, params: NEW
    waiting = User.find_by!(email_address: "hanako@example.com")

    assert_no_changes -> { [ User.count, waiting.reload.password_digest ] } do
      post sign_up_url, params: NEW.merge(password: "somebody else's password", password_confirmation: "somebody else's password")
    end
    assert_redirected_to email_verification_url
    assert_enqueued_email_with RegistrationsMailer, :already_registered, args: [ waiting ]
  end

  test "a mistake in the form is explained, the same for a registered address as for a new one, and nothing is sent" do
    create_user(email_address: "hanako@example.com")

    pages = [ "hanako@example.com", "nobody@example.com" ].map do |email_address|
      assert_no_changes -> { [ User.count, Book.count ] } do
        post sign_up_url, params: NEW.merge(email_address: email_address, password: "short", password_confirmation: "short")
      end
      assert_response :unprocessable_entity
      assert_select "p", text: "パスワードは12文字以上で入力してください"
      response.body.gsub(/name="authenticity_token" value="[^"]+"/, "").gsub(/(hanako|nobody)@example\.com/, "ADDRESS")
    end

    assert_equal pages.first, pages.second
    assert_no_enqueued_emails
  end

  # --- the link

  test "opening the link shows one button and changes nothing, however often" do
    post sign_up_url, params: NEW
    new_user = User.find_by!(email_address: "hanako@example.com")
    token = new_user.generate_token_for(:email_verification)

    assert_no_changes -> { [ new_user.reload.attributes, Book.count, Session.count ] } do
      3.times do
        get verify_email_url(token)
        assert_response :success
      end
    end
    assert_select "nav", count: 0
    assert_select "p", text: "hanako@example.com を、あなたのメールアドレスとして確認します。"
    assert_select "form[method=post][action='#{verify_email_path(token)}'] input[type=submit][value='このメールアドレスを確認する']"

    get root_url
    assert_redirected_to new_session_url # opening the link signed nobody in
  end

  test "the button verifies, opens the first book with its accounts and this year, signs in and lands on the dashboard" do
    travel_to Time.zone.local(2031, 5, 10) do
      post sign_up_url, params: NEW
      new_user = User.find_by!(email_address: "hanako@example.com")

      assert_difference -> { Book.count } => 1, -> { FiscalYear.count } => 1 do
        post verify_email_url(new_user.generate_token_for(:email_verification))
      end

      assert_equal Time.current, new_user.reload.verified_at
      new_book = new_user.books.sole
      assert new_book.sole_proprietor?
      assert_equal "帳簿", new_book.name
      assert_equal ChartOfAccounts::DEFAULTS.size, new_book.accounts.count
      assert_equal [ 2031 ], new_book.fiscal_years.pluck(:year)
      assert_equal new_user, Session.sole.user
      assert_redirected_to root_url
      follow_redirect!
      assert_redirected_to fiscal_year_url(new_book.fiscal_years.sole)
      follow_redirect!
      assert_select "#year-summary"
      assert_select "p", text: "メールアドレスを確認しました。帳簿の準備ができています。申告の種類は「設定」で変更できます。"
    end
  end

  test "the book is named in the language the person signed up in, whatever the browser that opens the link asks for" do
    post sign_up_url, params: NEW, headers: { "Accept-Language" => "en" }
    new_user = User.find_by!(email_address: "hanako@example.com")

    post verify_email_url(new_user.generate_token_for(:email_verification)), headers: { "Accept-Language" => "ja" }

    assert_equal "My books", new_user.books.sole.name
  end

  test "the link in the mail that was sent is the one that works" do
    perform_enqueued_jobs { post sign_up_url, params: NEW }
    link = ActionMailer::Base.deliveries.sole.text_part.body.decoded[%r{https?://\S+/email_verification/\S+}]

    get link
    assert_response :success
    post link
    assert_redirected_to root_url
    assert User.find_by!(email_address: "hanako@example.com").verified?
  end

  test "a link signs in once: afterwards it says the address is verified and to sign in" do
    waiting = create_user(email_address: "hanako@example.com", verified: false)
    token = waiting.generate_token_for(:email_verification)
    post verify_email_url(token)
    delete session_url

    assert_no_changes -> { [ Session.count, Book.count, waiting.reload.verified_at ] } do
      [ :get, :post ].each do |verb|
        public_send(verb, verify_email_url(token))
        assert_redirected_to new_session_url(email_address: "hanako@example.com")
        follow_redirect!
        assert_select "p", text: "このメールアドレスは確認済みです。ログインしてください。"
        assert_select "input[name=email_address][value='hanako@example.com']"
      end
    end
  end

  test "a link expires after a day" do
    waiting = create_user(verified: false)
    token = waiting.generate_token_for(:email_verification)

    travel 24.hours + 1.second do
      [ :get, :post ].each do |verb|
        public_send(verb, verify_email_url(token))
        assert_redirected_to new_session_url
        follow_redirect!
        assert_select "p", text: "確認用のリンクが無効か、期限が切れています。ログインすると、新しいリンクが届きます。"
      end
      assert_not waiting.reload.verified?
      assert_empty Session.all
    end

    travel 23.hours do
      post verify_email_url(token)
      assert_redirected_to root_url
    end
  end

  test "a made-up link, or another kind of link, is refused" do
    waiting = create_user(verified: false)

    [ "not-a-token", waiting.password_reset_token ].product([ :get, :post ]).each do |token, verb|
      public_send(verb, verify_email_url(token))
      assert_redirected_to new_session_url
      assert_equal "確認用のリンクが無効か、期限が切れています。ログインすると、新しいリンクが届きます。", flash[:alert]
    end
    assert_not waiting.reload.verified?
    assert_empty Session.all
  end

  test "an expired link for an address that is verified says nothing about it" do
    token = user.generate_token_for(:email_verification)

    travel 24.hours + 1.second do
      get verify_email_url(token)
      assert_redirected_to new_session_url
      assert_nil flash[:notice]
    end
  end

  # --- signing in before verifying

  test "the right password of an unverified user gets the inbox page and a fresh link, not the app" do
    waiting = create_user(email_address: "hanako@example.com", verified: false)

    assert_enqueued_email_with RegistrationsMailer, :verify, args: [ waiting ] do
      post session_url, params: { email_address: "hanako@example.com", password: PASSWORD }
    end
    assert_redirected_to email_verification_url
    assert_empty Session.all
    follow_redirect!
    assert_select "p", text: CHECK_YOUR_INBOX
    assert_select "form[action='#{email_verification_path}'] input[type=submit][value='メールをもう一度送る']"

    get root_url
    assert_redirected_to new_session_url
  end

  test "the resend button sends the link again" do
    waiting = create_user(verified: false)
    post session_url, params: { email_address: waiting.email_address, password: PASSWORD }

    assert_enqueued_email_with RegistrationsMailer, :verify, args: [ waiting ] do
      post email_verification_url
    end
    assert_redirected_to email_verification_url
    follow_redirect!
    assert_select "p", text: "メールをもう一度送りました。"
  end

  test "a wrong password for an unverified user is answered like any wrong password, and sends nothing" do
    waiting = create_user(verified: false)

    post session_url, params: { email_address: waiting.email_address, password: "not the password" }
    assert_redirected_to new_session_url(email_address: waiting.email_address)
    assert_no_enqueued_emails

    get email_verification_url # no inbox page for someone who didn't get that far
    assert_redirected_to new_session_url
    assert_no_enqueued_emails { post email_verification_url }
  end

  test "a verified user signs in as ever" do
    post session_url, params: { email_address: user.email_address, password: PASSWORD }

    assert_redirected_to root_url
    assert_no_enqueued_emails
  end

  # --- an instance without mail

  test "without mail an unverified user signs in directly, and the verification pages lead back to sign-in" do
    Rails.configuration.x.mail = false
    waiting = create_user(verified: false)
    token = waiting.generate_token_for(:email_verification)

    [ :get, :post ].each do |verb|
      public_send(verb, verify_email_url(token))
      assert_redirected_to new_session_url
    end
    assert_not waiting.reload.verified?
    get email_verification_url
    assert_redirected_to new_session_url
    post email_verification_url
    assert_redirected_to new_session_url

    post session_url, params: { email_address: waiting.email_address, password: PASSWORD }
    assert_redirected_to root_url
    assert_equal waiting, Session.sole.user
    assert_no_enqueued_emails
  end

  test "someone who signed up with mail on and signs in after it was turned off gets their book then" do
    post sign_up_url, params: NEW
    waiting = User.find_by!(email_address: "hanako@example.com")
    Rails.configuration.x.mail = false

    travel_to Time.zone.local(2031, 5, 10) do
      post session_url, params: { email_address: "hanako@example.com", password: PASSWORD }
      follow_redirect!
      assert_redirected_to fiscal_year_url(waiting.books.sole.fiscal_years.find_by!(year: 2031))
      follow_redirect!
      assert_response :success
      assert_equal ChartOfAccounts::DEFAULTS.size, waiting.books.sole.accounts.count
    end
  end

  test "without mail sign-up sends nothing" do
    Rails.configuration.x.mail = false

    assert_no_enqueued_emails { post sign_up_url, params: NEW }
    assert_redirected_to root_url
    assert_equal "hanako@example.com", Session.sole.user.email_address
  end

  # --- the other modes have no mail, whatever is set

  test "the personal instance and the demo are never an instance with mail" do
    %i[personal demo].each do |mode|
      Rails.configuration.x.public_send("#{mode}=", true)
      assert_not Freemon::Mail.enabled?, mode.to_s
      book

      get email_verification_url
      assert_redirected_to new_session_url
      waiting = create_user(verified: false)
      post verify_email_url(waiting.generate_token_for(:email_verification))
      assert_redirected_to new_session_url
      follow_redirect!
      assert_redirected_to root_url
      assert_not waiting.reload.verified?
    ensure
      Rails.configuration.x.public_send("#{mode}=", false)
    end
    assert_empty Session.where.not(user: user)
  end
end
