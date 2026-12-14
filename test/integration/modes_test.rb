# frozen_string_literal: true

require "test_helper"

# The three ways an instance runs (Freemon::Mode).
class ModesTest < ActionDispatch::IntegrationTest
  teardown do
    Rails.configuration.x.personal = false
    Rails.configuration.x.demo = false
  end

  test "an instance is hosted unless something says otherwise" do
    assert_equal :hosted, Freemon::Mode.name
    assert Freemon::Mode.hosted?
  end

  test "bin/freemon's instance is personal, even if DEMO_MODE were set as well" do
    Rails.configuration.x.personal = true
    Rails.configuration.x.demo = true

    assert_equal :personal, Freemon::Mode.name
    assert_not Freemon::Demo.enabled?
  end

  test "the demo is the demo" do
    Rails.configuration.x.demo = true

    assert_equal :demo, Freemon::Mode.name
    assert Freemon::Demo.enabled?
  end

  # --- hosted

  test "hosted: nothing is shown without signing in" do
    book.fiscal_years.create!(year: 2099)

    get root_url
    assert_redirected_to new_session_url
  end

  # --- personal: no login screen for the instance's one user

  test "personal: the owner is signed in without a login screen" do
    Rails.configuration.x.personal = true
    fiscal_year = book.fiscal_years.create!(year: 2099)

    get fiscal_year_url(fiscal_year)

    assert_response :success
    assert_equal user, Session.sole.user
    assert_select "nav", text: /ホーム/
    assert_select "form[action='#{session_path}']", count: 0 # and no ログアウト

    get fiscal_years_url
    assert_equal 1, Session.count # the same session from then on
  end

  test "personal: the sign-in and password pages lead straight in" do
    Rails.configuration.x.personal = true
    book

    get new_session_url
    assert_redirected_to root_url

    get new_password_url
    assert_redirected_to root_url
  end

  test "personal: only a request from this machine is signed in" do
    Rails.configuration.x.personal = true
    book.fiscal_years.create!(year: 2099)

    get root_url, headers: { "REMOTE_ADDR" => "203.0.113.7" }

    assert_redirected_to new_session_url
    assert_empty Session.all
  end

  test "personal: with more than one user nobody is signed in automatically" do
    Rails.configuration.x.personal = true
    book
    create_user

    get root_url
    assert_redirected_to new_session_url

    follow_redirect!
    assert_response :success # the login screen, as on a hosted instance
    assert_empty Session.all
  end

  test "personal: an instance nobody has set up shows the login screen rather than failing" do
    Rails.configuration.x.personal = true

    get root_url
    assert_redirected_to new_session_url
  end

  # --- demo: everyone shares the one book, and nobody signs in

  test "demo: a visitor sees the demo's book without a session" do
    Rails.configuration.x.demo = true
    fiscal_year = book.fiscal_years.create!(year: 2099)

    get fiscal_year_url(fiscal_year)

    assert_response :success
    assert_empty Session.all
    assert_nil cookies[:session_id]
    assert_select "form[action='#{session_path}']", count: 0
  end

  test "demo: there is nothing to sign in to or sign up for" do
    Rails.configuration.x.demo = true
    book

    get new_session_url
    assert_redirected_to root_url

    post session_url, params: { email_address: user.email_address, password: PASSWORD }
    assert_redirected_to root_url
    assert_empty Session.all

    get new_password_url
    assert_redirected_to root_url
  end

  test "demo: while its book is missing, pages say so instead of offering a login" do
    Rails.configuration.x.demo = true

    get root_url
    assert_response :service_unavailable

    get new_session_url
    assert_response :service_unavailable
  end
end
