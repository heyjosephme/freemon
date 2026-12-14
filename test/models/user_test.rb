# frozen_string_literal: true

require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "the email address is stripped and lowercased" do
    assert_equal "taro@example.com", User.new(email_address: " Taro@Example.COM ").email_address
  end

  test "an email address belongs to one user, whatever its case" do
    create_user(email_address: "taro@example.com")
    again = User.new(email_address: "TARO@example.com", password: PASSWORD)

    assert_not again.valid?
    assert_equal [ "このメールアドレスは使えません" ], again.errors[:email_address]
  end

  test "an email address has to look like one" do
    assert_includes User.new(email_address: "taro", password: PASSWORD).tap(&:valid?).errors[:email_address], "メールアドレスの形式が正しくありません"
    assert_includes User.new(email_address: " ", password: PASSWORD).tap(&:valid?).errors[:email_address], "メールアドレスを入力してください"
  end

  test "a password is at least 12 characters and at most 72 bytes" do
    user = User.new(email_address: "taro@example.com")

    user.password = "a" * 11
    assert_not user.valid?
    assert_equal [ "パスワードは12文字以上で入力してください" ], user.errors[:password]

    user.password = "あ" * 25 # 75 bytes
    assert_not user.valid?
    assert_equal [ "パスワードが長すぎます（72バイトまで）" ], user.errors[:password]

    user.password = "a" * 12
    assert user.valid?
  end

  test "a new user needs a password, and its confirmation has to match when given" do
    assert_equal [ "パスワードを入力してください" ], User.new(email_address: "taro@example.com").tap(&:valid?).errors[:password]

    user = User.new(email_address: "taro@example.com", password: PASSWORD, password_confirmation: "#{PASSWORD}!")
    assert_not user.valid?
    assert_equal [ "確認用のパスワードが一致しません" ], user.errors[:password_confirmation]
  end

  test "a saved user is valid without typing the password again" do
    assert User.find(create_user.id).valid?
  end

  test "only the digest of a password is stored" do
    saved = User.find(create_user.id)

    assert_not_includes saved.attributes.values, PASSWORD
    assert saved.authenticate(PASSWORD)
    assert_not saved.authenticate("#{PASSWORD}!")
  end

  test "deleting a user ends their sessions" do
    user = create_user
    user.sessions.create!

    assert_difference -> { Session.count }, -1 do
      user.destroy
    end
  end
end
