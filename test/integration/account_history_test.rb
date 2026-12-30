# frozen_string_literal: true

require "test_helper"

# 勘定科目 through its form: what is recorded in the history, and as whose.
class AccountHistoryTest < ActionDispatch::IntegrationTest
  setup { sign_in }

  test "an account added and edited on the form is recorded as the signed-in user's; the English name alone records nothing" do
    post accounts_path, params: { account: { code: "520", name: "研修費", account_type: "expense" } }
    added = book.accounts.find_by!(code: "520")
    patch account_path(added), params: { account: { code: "520", name: "研修費", name_en: "Training", account_type: "expense" } }
    patch account_path(added), params: { account: { code: "520", name: "研修費", name_en: "Training", account_type: "expense" } }
    patch account_path(added), params: { account: { code: "520", name: "研修・セミナー費", name_en: "Training", account_type: "expense" } }
    patch account_path(added), params: { account: { code: "520", name: "研修・セミナー費", name_en: "Training", account_type: "asset" } }

    versions = book.ledger_versions.of(LedgerHistory::ACCOUNT, added.id)
    assert_equal [ %w[created 研修費 expense], %w[corrected 研修・セミナー費 expense], %w[corrected 研修・セミナー費 asset] ],
                 versions.map { |version| [ version.event, *version.content.values_at("name", "account_type") ] }
    assert_equal [ user.id ], versions.map(&:user_id).uniq
    assert_equal "Training", added.reload.name_en
  end
end
