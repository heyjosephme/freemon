# frozen_string_literal: true

# Adding or editing one of the book's bank accounts (事業者情報の振込先).
class Views::BankAccounts::Form < Views::Base
  def initialize(bank_account:)
    @bank_account = bank_account
  end

  def view_template
    action = @bank_account.persisted? ? "edit" : "new"
    render PageHeader.new(title: t(".title.#{action}"), back_path: business_profile_path)

    form_with(model: @bank_account, class: "max-w-2xl space-y-6") do |f|
      render Card.new do
        field(f, :label, t(".label"), placeholder: t(".label_example"), hint: t(".label_hint"))
        field(f, :bank_name, t(".bank_name"))
        field(f, :branch, t(".branch"))
        div(class: "mb-4") do
          f.label :account_type, t(".account_type"), class: LABEL
          f.select :account_type, BankAccount.account_type_choices, {}, class: "block w-full #{INPUT}"
        end
        field(f, :number, t(".number"))
        field(f, :holder, t(".holder"), placeholder: t(".holder_example"))
        # The default stays the default until another takes over, so it has nothing to tick.
        unless @bank_account.is_default_in_database
          label(class: "mb-4 inline-flex items-center gap-2 text-sm text-ink") do
            f.check_box :is_default, class: CHECKBOX
            plain t(".is_default")
          end
        end

        div(class: "flex gap-3 pt-4") do
          f.submit(@bank_account.persisted? ? t("common.update") : t("common.add"), class: Button.classes)
          a(href: business_profile_path, class: Button.classes(variant: :secondary)) { t("common.cancel") }
        end
      end
    end
  end

  private

  def field(f, attr, label, hint: nil, **opts)
    div(class: "mb-4") do
      f.label attr, label, class: LABEL
      f.text_field attr, class: "block w-full #{INPUT}", **opts
      p(class: "mt-1 text-sm text-muted") { hint } if hint
      @bank_account.errors[attr].each { |error| p(class: "mt-1 text-sm text-negative") { error } }
    end
  end
end
