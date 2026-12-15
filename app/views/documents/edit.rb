# frozen_string_literal: true

class Views::Documents::Edit < Views::Base
  def initialize(document:, clients:, addresses:, bank_accounts:)
    @document = document
    @clients = clients
    @addresses = addresses
    @bank_accounts = bank_accounts
  end

  def view_template
    render PageHeader.new(title: t(".title.#{@document.kind}"), back_path: @document.persisted? ? document_path(@document) : documents_path)
    render Views::Documents::Form.new(document: @document, clients: @clients, addresses: @addresses, bank_accounts: @bank_accounts)
  end
end
