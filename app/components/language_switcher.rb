# frozen_string_literal: true

# 日本語 / English / …: one button per language, each named in itself. It
# posts to LocalesController, which remembers the choice on the user (signed
# in) and in a cookie (everyone). Shown in the sidebar and under the cards of
# the pages before signing in.
class Components::LanguageSwitcher < Components::Base
  CHOICE = "rounded px-1.5 py-0.5 text-xs"

  def initialize(class: nil)
    @class = binding.local_variable_get(:class)
  end

  def view_template
    form_with(url: locale_path, method: :patch, id: "language-switcher",
              class: "flex items-center gap-1 whitespace-nowrap text-muted #{@class}", aria: { label: t(".label") }) do
      render Components::Icon.new("languages", class: "mr-1 h-4 w-4 shrink-0")
      Freemon::Locale.choices.each do |code, name|
        if code == I18n.locale.to_s
          span(class: "#{CHOICE} font-semibold text-primary", lang: code, aria_current: "true") { name }
        else
          button(type: "submit", name: "locale", value: code, lang: code,
                 class: "#{CHOICE} cursor-pointer hover:bg-sunken hover:text-ink") { name }
        end
      end
    end
  end
end
