# frozen_string_literal: true

class Views::Documents::Edit < Views::Base
  def initialize(document:, clients:)
    @document = document
    @clients = clients
  end

  def view_template
    render PageHeader.new(title: t(".title.#{@document.kind}"), back_path: @document.persisted? ? document_path(@document) : documents_path)
    render Views::Documents::Form.new(document: @document, clients: @clients)
  end
end
