# frozen_string_literal: true

class Views::Accounts::Edit < Views::Base
  def initialize(account:)
    @account = account
  end

  def view_template
    render PageHeader.new(title: t(".title"), back_path: accounts_path)
    render Views::Accounts::Form.new(account: @account)
  end
end
