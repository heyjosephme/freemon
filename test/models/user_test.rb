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

  # --- the account page's settings

  test "a display name is optional, trimmed and at most 40 characters" do
    assert_nil create_user.display_name
    assert_equal "山田 太郎", User.new(display_name: "  山田 太郎 ").display_name
    assert_nil User.new(display_name: "   ").display_name

    user = create_user
    assert user.update(display_name: "あ" * 40)
    assert_not user.update(display_name: "あ" * 41)
    assert_equal [ "表示名は40文字以内で入力してください" ], user.errors[:display_name]
  end

  test "a password challenge is checked whenever one is given, an empty one included" do
    user = create_user

    assert user.update(display_name: "太郎") # none given: nothing to check
    assert_not user.update(display_name: "次郎", password_challenge: "")
    assert_not user.update(display_name: "次郎", password_challenge: "not the password")
    assert_equal [ "現在のパスワードが正しくありません" ], user.errors[:password_challenge]
    assert user.update(display_name: "次郎", password_challenge: PASSWORD)
  end

  test "a challenge is against the password as it was, not the one being set" do
    user = create_user

    assert_not user.update(password: "a brand new passphrase", password_challenge: "a brand new passphrase")
    assert user.update(password: "a brand new passphrase", password_challenge: PASSWORD)
  end

  test "a pending address is normalised, has to look like one and can't be the address itself" do
    user = create_user(email_address: "taro@example.com")

    assert user.update(unconfirmed_email_address: " Hanako@Example.COM ")
    assert_equal "hanako@example.com", user.unconfirmed_email_address
    assert_not user.update(unconfirmed_email_address: "hanako")
    assert_equal [ "メールアドレスの形式が正しくありません" ], user.errors[:unconfirmed_email_address]
    assert_not user.update(unconfirmed_email_address: "TARO@example.com")
    assert_equal [ "現在のメールアドレスと同じです" ], user.errors[:unconfirmed_email_address]
    create_user(email_address: "jiro@example.com")
    assert user.update(unconfirmed_email_address: "jiro@example.com") # somebody else's: not said until it is confirmed
  end

  test "confirming makes the pending address the address" do
    user = create_user(email_address: "taro@example.com", verified: false)
    assert_not user.confirm_email_change # nothing pending

    user.update!(unconfirmed_email_address: "hanako@example.com")
    assert user.confirm_email_change
    assert_equal [ "hanako@example.com", nil ], user.reload.values_at(:email_address, :unconfirmed_email_address)
    assert user.verified?

    user.update!(unconfirmed_email_address: "taro@example.com")
    assert user.confirm_email_change(verified: false) # changed where there is no mail: nobody checked it
    assert_equal "taro@example.com", user.reload.email_address
    assert_not user.verified?
  end

  test "confirming an address that is someone else's fails and drops the change" do
    create_user(email_address: "hanako@example.com")
    user = create_user(email_address: "taro@example.com")
    user.update!(unconfirmed_email_address: "hanako@example.com")

    assert_not user.confirm_email_change
    assert_equal [ "taro@example.com", nil ], user.reload.values_at(:email_address, :unconfirmed_email_address)
    assert user.verified?
  end

  test "the link of a change is for one pending address of one address, for a day" do
    user = create_user(email_address: "taro@example.com")
    user.update!(unconfirmed_email_address: "hanako@example.com")
    token = user.generate_token_for(:email_change)

    assert_equal user, User.find_by_token_for(:email_change, token)
    assert_nil User.find_by_token_for(:email_verification, token) # each link for its own purpose
    assert_nil User.find_by_token_for(:email_change, user.generate_token_for(:email_verification))
    travel(24.hours + 1.second) { assert_nil User.find_by_token_for(:email_change, token) }

    user.update!(unconfirmed_email_address: "jiro@example.com")
    assert_nil User.find_by_token_for(:email_change, token)
    user.update!(unconfirmed_email_address: "hanako@example.com")
    assert_equal user, User.find_by_token_for(:email_change, token) # the same change again
    user.confirm_email_change
    assert_nil User.find_by_token_for(:email_change, token)
  end
end
