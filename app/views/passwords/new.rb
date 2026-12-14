# frozen_string_literal: true

class Views::Passwords::New < Views::Base
  def view_template
    render SignInCard.new(title: "パスワードの再設定 (Reset password)") do
      p(class: "mb-4 text-sm text-muted") { "登録したメールアドレスに、再設定用のリンクを送ります。" }
      form_with(url: passwords_path, class: "space-y-4") do |f|
        div do
          f.label :email_address, "メールアドレス (Email)", class: LABEL
          f.email_field :email_address, required: true, autofocus: true, autocomplete: "username", class: "block w-full #{INPUT}"
        end
        f.submit "再設定用のリンクを送る", class: "w-full #{Button.classes}"
      end
      p(class: "mt-6 text-sm") { a(href: new_session_path, class: LINK) { "ログインに戻る" } }
    end
  end
end
