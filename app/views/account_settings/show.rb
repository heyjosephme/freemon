# frozen_string_literal: true

# アカウント設定: the person who signs in, not any of their books. `credentials`
# is whether there is a password and an address to change (a hosted instance;
# nobody signs in to the personal one), `mail` whether a new address waits for
# a link (Freemon::Mail), and `failed` the section whose form was refused, so
# its messages appear in that section only. This is the one page that shows
# the email address.
class Views::AccountSettings::Show < Views::Base
  def initialize(user:, credentials:, mail:, failed: nil)
    @user = user
    @credentials = credentials
    @mail = mail
    @failed = failed
  end

  def view_template
    render PageHeader.new(title: t(".title"))
    div(class: "max-w-2xl space-y-6") do
      profile
      if @credentials
        password
        email
      end
    end
  end

  private

  def profile
    render Card.new(title: t(".profile")) do
      form_with(model: @user, scope: :user, url: account_settings_path, method: :patch, id: "profile-form", class: "space-y-4") do |f|
        div do
          f.label :display_name, t(".display_name"), class: LABEL
          f.text_field :display_name, maxlength: User::DISPLAY_NAME_LENGTH, autocomplete: "nickname", class: "block w-full #{INPUT}"
          p(class: "mt-1 text-sm text-muted") { t(".display_name_hint") }
          errors_for :display_name, section: :profile
        end
        div do
          f.label :locale, t(".language"), class: LABEL
          f.select :locale, Freemon::Locale.choices.map(&:reverse), {}, class: "block w-full #{INPUT}"
          errors_for :locale, section: :profile
        end
        f.submit t("common.save"), class: Button.classes
      end
    end
  end

  def password
    render Card.new(title: t(".password")) do
      form_with(url: password_account_settings_path, method: :patch, id: "password-form", class: "space-y-4") do |f|
        current_password_field f, id: "password_current_password"
        div do
          f.label :password, t(".new_password"), class: LABEL
          f.password_field :password, required: true, autocomplete: "new-password",
                                      minlength: User::PASSWORD_LENGTH.min, maxlength: User::PASSWORD_LENGTH.max, class: "block w-full #{INPUT}"
          p(class: "mt-1 text-sm text-muted") { t(".password_hint", count: User::PASSWORD_LENGTH.min) }
          errors_for :password, section: :password
        end
        div do
          f.label :password_confirmation, t(".password_confirmation"), class: LABEL
          f.password_field :password_confirmation, required: true, autocomplete: "new-password",
                                                   maxlength: User::PASSWORD_LENGTH.max, class: "block w-full #{INPUT}"
          errors_for :password_confirmation, section: :password
        end
        p(class: "text-sm text-muted") { t(".other_sessions_end") }
        f.submit t(".change_password"), class: Button.classes
      end
    end
  end

  def email
    render Card.new(title: t(".email_address")) do
      p(class: "mb-4 text-sm text-ink", id: "current-email-address") do
        plain t(".current_email_address")
        whitespace
        strong(class: "font-semibold") { @user.email_address_in_database }
      end
      pending_change if @mail && pending_address

      form_with(url: email_account_settings_path, method: :patch, id: "email-form", class: "space-y-4") do |f|
        div do
          f.label :email_address, t(".new_email_address"), class: LABEL
          f.email_field :email_address, value: (@user.unconfirmed_email_address if @failed == :email), required: true,
                                        autocomplete: "email", class: "block w-full #{INPUT}"
          p(class: "mt-1 text-sm text-muted") { @mail ? t(".email_hint_with_mail") : t(".email_hint_without_mail") }
          errors_for :unconfirmed_email_address, section: :email
        end
        current_password_field f, id: "email_current_password"
        f.submit t(".change_email_address"), class: Button.classes
      end
    end
  end

  # A change that waits for its link, with the way to drop it.
  def pending_change
    div(class: "mb-4 rounded-md border border-info-line bg-info-soft p-4 text-sm text-info", id: "pending-email-change") do
      p { t(".pending", email_address: pending_address) }
      button_to t(".cancel_pending"), email_account_settings_path, method: :delete, class: "mt-2 cursor-pointer #{LINK}"
    end
  end

  def pending_address = @user.unconfirmed_email_address_in_database

  # Both forms that ask for it are on the page, so each field has its own id.
  def current_password_field(form, id:)
    section = id.delete_suffix("_current_password").to_sym
    div do
      form.label :current_password, t(".current_password"), for: id, class: LABEL
      form.password_field :current_password, id: id, required: true, autocomplete: "current-password",
                                             maxlength: User::PASSWORD_LENGTH.max, class: "block w-full #{INPUT}"
      errors_for :password_challenge, section: section
    end
  end

  def errors_for(attribute, section:)
    return unless @failed == section

    @user.errors[attribute].each { |error| p(class: "mt-1 text-sm text-negative") { error } }
  end
end
