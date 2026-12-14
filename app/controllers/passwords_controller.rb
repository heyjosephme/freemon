# frozen_string_literal: true

# Password reset by email. Only on a hosted instance: the others have no
# passwords to forget.
class PasswordsController < ApplicationController
  include SignInPages

  allow_unauthenticated_access
  before_action :redirect_signed_in
  before_action :hosted_only
  # Before the token is looked at, so guesses at one are counted as well.
  rate_limit to: 10, within: 3.minutes, only: %i[create update], name: "password-reset", store: Freemon::RateLimit,
             with: -> { redirect_to new_password_path, alert: TRY_LATER }
  before_action :set_user_by_token, only: %i[edit update]

  def new
    render Views::Passwords::New.new
  end

  # The same answer whether or not the address belongs to anyone.
  def create
    if (user = User.find_by(email_address: params[:email_address].to_s))
      PasswordsMailer.reset(user).deliver_later
    end

    redirect_to new_session_path, notice: "登録済みのメールアドレスであれば、パスワード再設定の案内を送信しました。"
  end

  def edit
    render Views::Passwords::Edit.new(user: @user, token: params[:token])
  end

  # A new password signs every browser out.
  def update
    if new_password? && @user.update(password: params[:password].to_s, password_confirmation: params[:password_confirmation].to_s)
      @user.sessions.destroy_all
      redirect_to new_session_path, notice: "パスワードを変更しました。新しいパスワードでログインしてください。"
    else
      render Views::Passwords::Edit.new(user: @user, token: params[:token]), status: :unprocessable_entity
    end
  end

  private

  def hosted_only
    redirect_to new_session_path unless Freemon::Mode.hosted?
  end

  # has_secure_password takes an empty password to mean "no change".
  def new_password?
    return true if params[:password].present?

    @user.errors.add(:password, "パスワードを入力してください")
    false
  end

  def set_user_by_token
    @user = User.find_by_password_reset_token!(params[:token])
  rescue ActiveSupport::MessageVerifier::InvalidSignature
    redirect_to new_password_path, alert: "再設定用のリンクが無効か、期限が切れています。もう一度お試しください。"
  end
end
