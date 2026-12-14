# frozen_string_literal: true

class Views::Revenues::Form < Views::Base
  def initialize(fiscal_year:, revenue:, back_path:, return_to: nil)
    @fiscal_year = fiscal_year
    @revenue = revenue
    @back_path = back_path
    @return_to = return_to
  end

  def view_template
    url = @revenue.persisted? ? fiscal_year_revenue_path(@fiscal_year, @revenue) : fiscal_year_revenues_path(@fiscal_year)

    form_with(model: @revenue, url: url, class: "max-w-2xl space-y-6") do |f|
      input(type: "hidden", name: "return_to", value: @return_to) if @return_to
      render Card.new do
        field(f, :client_name, "取引先名 (Client Name)", type: :text_field)
        field(f, :amount, "金額 (税込) (Amount, tax included)", type: :number_field, min: 1, placeholder: "¥")
        field(f, :withholding_tax, "源泉徴収税額 (Tax withheld by client)", type: :number_field, min: 0, placeholder: "¥0",
          hint: "取引先が差し引いて納めた所得税があれば入力します。金額（税込）は差し引く前のままにします。確定申告で納付済みの税額として差し引かれます。")
        field(f, :date, "日付 (Date)", type: :date_field)

        if Freemon::Demo.enabled?
          p(class: "mb-4 text-sm text-muted") { "デモではファイルを添付できません。" }
        else
          div(class: "mb-4") do
            f.label :invoices, "請求書・証憑 (Invoices/Documents)", class: LABEL
            f.file_field :invoices, multiple: true, accept: ".pdf,.png,.jpg,.jpeg",
              class: "block w-full text-sm text-muted file:mr-4 file:py-2 file:px-4 file:rounded-md file:border-0 file:text-sm file:font-medium file:cursor-pointer file:bg-primary-soft file:text-primary hover:file:bg-primary-line"
            p(class: "mt-1 text-sm text-muted") { "PDF, PNG, JPG (複数選択可)" }
          end

          render AttachedFiles.new(attachments: @revenue.invoices, field_name: "revenue[invoices][]",
                                   file_path: ->(invoice) { fiscal_year_revenue_invoice_path(@fiscal_year, @revenue, invoice) })
        end

        div(class: "flex gap-3 pt-4") do
          f.submit(@revenue.persisted? ? "更新" : "登録",
            class: Button.classes)
          a(href: @back_path,
            class: Button.classes(variant: :secondary)) { "キャンセル" }
        end
      end
    end
  end

  private

  def field(f, attr, label, type:, hint: nil, **opts)
    div(class: "mb-4") do
      f.label attr, label, class: LABEL
      f.send(type, attr, class: input_classes, **opts)
      p(class: "mt-1 text-sm text-muted") { hint } if hint
      @revenue.errors[attr].each do |error|
        p(class: "mt-1 text-sm text-negative") { error }
      end
    end
  end

  def input_classes
    "block w-full #{INPUT}"
  end
end
