# frozen_string_literal: true

# An account's own history: its code, name and type as they were, change by
# change. Every entry that uses the account reads differently after one of
# these, which is why they are kept. Read-only.
class Views::Accounts::History < Views::Base
  def initialize(account:, history:)
    @account = account
    @history = history
  end

  def view_template
    render PageHeader.new(title: t(".title", account: @account.display_name), back_path: accounts_path)

    render LedgerVersions.new(history: @history, all_path: history_account_path(@account, all: 1))
  end
end
