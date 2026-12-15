# frozen_string_literal: true

# 日本語 / English / …: one button per language, each named in itself. It
# posts to LocalesController, which remembers the choice on the user (signed
# in) and in a cookie (everyone). Shown in the sidebar's account menu and under
# the cards of the pages before signing in.
class Components::LanguageSwitcher < Components::Base
  CHOICE = "rounded px-1.5 py-0.5 text-xs"
  MENU_CHOICE = "block w-full py-1.5 pl-[2.625rem] pr-4 text-left text-sm"

  # `menu:` is the sidebar's account menu, where the choices are rows under 言語
  # instead of a line of their own.
  def initialize(class: nil, menu: false)
    @class = binding.local_variable_get(:class)
    @menu = menu
  end

  def view_template
    form_with(url: locale_path, method: :patch, id: "language-switcher",
              class: (@menu ? "pb-1 #{@class}" : "flex items-center gap-1 whitespace-nowrap text-muted #{@class}"), aria: { label: t(".label") }) do
      render Components::Icon.new("languages", class: "mr-1 h-4 w-4 shrink-0") unless @menu
      choice = @menu ? MENU_CHOICE : CHOICE
      Freemon::Locale.choices.each do |code, name|
        if code == I18n.locale.to_s
          span(class: "#{choice} font-semibold text-primary", lang: code, aria_current: "true") { name }
        else
          button(type: "submit", name: "locale", value: code, lang: code,
                 class: "#{choice} cursor-pointer hover:bg-sunken hover:text-ink") { name }
        end
      end
    end
  end
end
