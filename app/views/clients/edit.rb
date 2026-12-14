# frozen_string_literal: true

class Views::Clients::Edit < Views::Base
  def initialize(client:)
    @client = client
  end

  def view_template
    render PageHeader.new(title: t(".title"), back_path: clients_path)
    render Views::Clients::Form.new(client: @client)
  end
end
