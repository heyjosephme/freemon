# frozen_string_literal: true

# The interface's text comes from config/locales, never from a string in the
# code. A key that starts with a dot belongs to the class that asks:
# t(".title") in Views::Expenses::Index is views.expenses.index.title.
# A missing key raises in development and test (config.i18n).
module Components::Translating
  def self.included(base) = base.extend(ClassMethods)

  module ClassMethods
    def translation_scope = @translation_scope ||= name.underscore.tr("/", ".")
  end

  def t(key, **)
    key = "#{self.class.translation_scope}#{key}" if key.to_s.start_with?(".")
    I18n.t(key, **)
  end

  # A date in the language's own order: l(date, format: :month_day).
  def l(value, **) = I18n.l(value, **)

  # An official term from config/glossary.yml: "青色申告" in Japanese,
  # "Blue return (青色申告)" elsewhere.
  def term(key) = Freemon::Glossary.term(key)
end
