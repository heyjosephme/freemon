# frozen_string_literal: true

require "test_helper"
require "rake"

class UsersTasksTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("users:create")
    Rake::Task["users:create"].reenable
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
end
