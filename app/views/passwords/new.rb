# frozen_string_literal: true

# パスワードの再設定. Where the instance sends no mail there is no form to
# fill in, only who to ask: the same words for everyone.
class Views::Passwords::New < Views::Base
  def initialize(mail:)
    @mail = mail
  end

  def view_template
    render SignInCard.new(title: t(".title")) do
      @mail ? request_form : p(class: "text-sm text-ink") { t(".ask_administrator") }
      p(class: "mt-6 text-sm") { a(href: new_session_path, class: LINK) { t(".back_to_sign_in") } }
    end
  end

  private

  def request_form
    p(class: "mb-4 text-sm text-muted") { t(".intro") }
    form_with(url: passwords_path, class: "space-y-4") do |f|
      div do
        f.label :email_address, t(".email_address"), class: LABEL
        f.email_field :email_address, required: true, autofocus: true, autocomplete: "username", class: "block w-full #{INPUT}"
      end
      f.submit t(".submit"), class: "w-full #{Button.classes}"
    end
  end
end
