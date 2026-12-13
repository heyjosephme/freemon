# frozen_string_literal: true

class Views::Clients::Edit < Views::Base
  def initialize(client:)
    @client = client
  end

  def view_template
    render PageHeader.new(title: "取引先の編集", back_path: clients_path)
    render Views::Clients::Form.new(client: @client)
  end
end
