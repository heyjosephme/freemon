# frozen_string_literal: true

class Views::Documents::New < Views::Base
  def initialize(document:, clients:, addresses:, bank_accounts:, copied_from: nil)
    @document = document
    @clients = clients
    @addresses = addresses
    @bank_accounts = bank_accounts
    @copied_from = copied_from
  end

  def view_template
    render PageHeader.new(title: t(".title.#{@document.kind}"), back_path: @copied_from ? document_path(@copied_from) : documents_path)
    if @copied_from
      p(id: "copy-note", class: "mb-4 max-w-4xl text-sm text-muted") do
        t(".copy_note", number: @copied_from.number, month_example: t(".copy_month_example"))
      end
    end
    # 複製 starts on the first line's quantity: type the hours, press Enter.
    render Views::Documents::Form.new(document: @document, clients: @clients, addresses: @addresses, bank_accounts: @bank_accounts, focus_quantity: @copied_from.present?)
  end
end
