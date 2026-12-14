# frozen_string_literal: true

class Views::Accounts::Form < Views::Base
  def initialize(account:)
    @account = account
  end

  def view_template
    form_with(model: @account, class: "max-w-2xl space-y-6") do |f|
      render Card.new do
        div(class: "mb-4") do
          f.label :code, t(".code"), class: LABEL
          f.text_field :code, class: input_classes, placeholder: t(".code_example")
          errors_for(:code)
        end

        div(class: "mb-4") do
          f.label :name, t(".name"), class: LABEL
          f.text_field :name, class: input_classes, placeholder: t(".name_example")
          errors_for(:name)
        end

        div(class: "mb-4") do
          f.label :name_en, t(".name_en"), class: LABEL
          f.text_field :name_en, class: input_classes, placeholder: t(".name_en_example")
        end

        div(class: "mb-4") do
          f.label :account_type, t(".account_type"), class: LABEL
          f.select :account_type, Account::ACCOUNT_TYPE_TERMS.keys.map { |type| [ Account.account_type_label(type), type ] }, {}, class: input_classes
          errors_for(:account_type)
        end

        div(class: "flex gap-3 pt-4") do
          f.submit(@account.persisted? ? t("common.update") : t("common.create"),
            class: Button.classes)
          a(href: accounts_path,
            class: Button.classes(variant: :secondary)) { t("common.cancel") }
        end
      end
    end
  end

  private

  def errors_for(field)
    @account.errors[field].each do |error|
      p(class: "mt-1 text-sm text-negative") { error }
    end
  end

  def input_classes
    "block w-full #{INPUT}"
  end
end
