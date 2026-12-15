# frozen_string_literal: true

require "test_helper"
require "rake"

class UsersTasksTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("users:create")
    Rake::Task["users:create"].reenable
    Rake::Task["users:reset_password"].reenable
  end

  teardown do
    ENV.delete("EMAIL")
    ENV.delete("PASSWORD")
  end

  test "users:create adds a user who can sign in, with a first book" do
    ENV["EMAIL"] = "Taro@Example.com"
    ENV["PASSWORD"] = PASSWORD

    output, = capture_io { Rake::Task["users:create"].invoke }

    created = User.authenticate_by(email_address: "taro@example.com", password: PASSWORD)
    assert_equal ChartOfAccounts::DEFAULTS.size, created.books.sole.accounts.count
    assert created.verified? # the administrator made them: no link to open, with or without mail
    assert_match "Created taro@example.com with the book 「帳簿」.", output
  end

  test "users:create says why it couldn't, and makes nothing" do
    ENV["EMAIL"] = "taro@example.com"
    ENV["PASSWORD"] = "short"

    assert_no_changes -> { [ User.count, Book.count ] } do
      _, errors = capture_io do
        assert_raises(SystemExit) { Rake::Task["users:create"].invoke }
      end
      assert_match "Not created: パスワードは12文字以上で入力してください", errors
    end
  end

  test "users:reset_password sets a random password, prints it once and ends the user's sessions" do
    session = user.sessions.create!
    elsewhere = create_user.sessions.create!
    ENV["EMAIL"] = " #{user.email_address.upcase} "

    output, = capture_io { Rake::Task["users:reset_password"].invoke }

    password = output[/^New password for #{Regexp.escape(user.email_address)}: (\S+)$/, 1]
    assert_operator password.length, :>=, 24
    assert_equal user, User.authenticate_by(email_address: user.email_address, password: password)
    assert_nil User.authenticate_by(email_address: user.email_address, password: PASSWORD)
    assert_equal 1, output.scan(password).size
    assert_not Session.exists?(session.id)
    assert Session.exists?(elsewhere.id) # nobody else is signed out
  end

  test "users:reset_password gives a different password every time" do
    ENV["EMAIL"] = user.email_address

    passwords = 2.times.map do
      Rake::Task["users:reset_password"].reenable
      capture_io { Rake::Task["users:reset_password"].invoke }.first[/: (\S+)$/, 1]
    end

    assert_equal 2, passwords.uniq.size
  end

  test "users:reset_password changes nothing for an address nobody has, or without one" do
    user
    [ "nobody@example.com", nil ].each do |email|
      ENV["EMAIL"] = email
      Rake::Task["users:reset_password"].reenable

      assert_no_changes -> { User.pluck(:password_digest) } do
        _, errors = capture_io { assert_raises(SystemExit) { Rake::Task["users:reset_password"].invoke } }
        assert_match(email ? "No user has the address nobody@example.com." : "Usage: bin/rails users:reset_password", errors)
      end
    end
  end
end
