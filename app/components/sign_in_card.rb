# frozen_string_literal: true

# The frame of a page shown before signing in (ログイン, パスワードの再設定):
# the app's name over a narrow card.
class Components::SignInCard < Components::Base
  def initialize(title:)
    @title = title
  end

  def view_template(&)
    div(class: "mx-auto max-w-sm pt-8 sm:pt-16") do
      p(class: "mb-6 text-center font-display text-3xl font-semibold tracking-wide text-primary") { "Freemon" }
      render Components::Card.new do
        h1(class: "mb-4 font-display text-xl font-semibold text-ink") { @title }
        yield
      end
      render Components::LanguageSwitcher.new(class: "mt-6 justify-center")
    end
  end
end
