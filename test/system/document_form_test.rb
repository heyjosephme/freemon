# frozen_string_literal: true

require "application_system_test_case"

# The JavaScript side of the 請求書 form (Chrome): adding and removing rows,
# and totals that follow the lines as they're typed.
class DocumentFormTest < ApplicationSystemTestCase
  setup { sign_in }

  setup do
    book.clients.create!(name: "株式会社テックコープ")
  end

  teardown do
    page.current_window.resize_to(1400, 1400) # the size every Chrome test starts from
  end

  test "rows are added and removed, and the totals follow what's typed" do
    visit new_document_path
    assert_selector ".line-fields", count: 3

    fill_line 0, "ウェブデザイン制作", 1, 1_200_000
    fill_line 1, "お茶菓子", 3, 1_280, rate: "8% (軽減)"
    # 1,203,840 + 120,000 + 307
    assert_selector "[data-document-form-target='total']", text: "¥1,324,147"
    assert_selector "[data-document-form-target='due']", text: "¥1,324,147"

    check "源泉徴収する"
    # 102,100 + 203,840 × 20.42% (41,624)
    assert_selector "[data-document-form-target='withholdingTax']", text: "-¥143,724"
    assert_selector "[data-document-form-target='due']", text: "¥1,180,423"

    check "単価は税込"
    # tax taken out: 1,200,000 × 10 / 110 = 109,090 and 3,840 × 8 / 108 = 284
    assert_selector "[data-document-form-target='tax']", text: "¥109,374"
    assert_selector "[data-document-form-target='total']", text: "¥1,203,840"
    uncheck "単価は税込"

    click_on "＋ 行を追加"
    assert_selector ".line-fields", count: 4
    within(all(".line-fields").last) do
      find("input[name$='[description]']").fill_in with: "交通費 (立替)"
      find("input[name$='[unit_price]']").fill_in with: "1000"
      find("select[name$='[tax_rate]']").select "対象外"
    end
    assert_selector "[data-document-form-target='total']", text: "¥1,325,147"

    within(all(".line-fields")[1]) { find("button[aria-label='この行を削除']").click }
    assert_selector ".line-fields", count: 3
    assert_selector "[data-document-form-target='total']", text: "¥1,321,000"

    select "株式会社テックコープ", from: "取引先"
    click_on "下書きを保存"
    assert_text "下書きを保存しました。"

    document = Document.sole
    assert_equal [ "ウェブデザイン制作", "交通費 (立替)" ], document.lines.map(&:description)
    assert_equal 1_321_000, document.totals.total
    # Withheld on 1,201,000: 102,100 + 201,000 × 20.42% (41,044) = 143,144
    assert_equal 1_177_856, document.totals.amount_due
  end


  test "choosing a client with 支払条件 fills the due date, and follows the issue date until the user types one" do
    book.clients.create!(name: "合同会社デザインラボ", payment_terms: :end_of_next_month)
    visit new_document_path
    assert_field "支払期限", with: ""

    fill_in "発行日", with: Date.new(2030, 1, 31)
    select "合同会社デザインラボ", from: "取引先"
    assert_field "支払期限", with: "2030-02-28"

    fill_in "発行日", with: Date.new(2030, 12, 10)
    assert_field "支払期限", with: "2031-01-31"

    # A date the user typed stays, whatever changes after it.
    fill_in "支払期限", with: Date.new(2031, 2, 10)
    fill_in "発行日", with: Date.new(2030, 11, 30)
    select "株式会社テックコープ", from: "取引先"
    select "合同会社デザインラボ", from: "取引先"
    assert_field "支払期限", with: "2031-02-10"
  end


  test "複製 lands on the first quantity with its value selected, so typing the hours and Enter saves next month's draft" do
    source = book.documents.new(client: Client.first, issued_on: Date.new(2030, 11, 30), subject: "開発 (11月分)")
    source.lines.build(description: "開発", quantity: 160, unit: "時間", unit_price: 5_000)
    source.save!

    visit document_path(source)
    click_on "複製"

    assert_field "件名", with: "開発 (12月分)"
    assert_equal "document[lines_attributes][0][quantity]", evaluate_script("document.activeElement.name")
    assert_equal "160", evaluate_script("window.getSelection().toString() || document.activeElement.value")
    send_keys "148", :enter

    assert_text "下書きを保存しました。"
    copy = Document.order(:id).last
    assert_equal [ "INV-2030-002", Date.new(2030, 12, 31), 148 ], [ copy.number, copy.issued_on, copy.lines.sole.quantity ]
    assert_equal 160, source.reload.lines.sole.quantity
  end


  test "the preview beside the form follows what's typed, and says what's missing until it can render" do
    book.create_business_profile!(trade_name: "山田デザイン事務所")
    page.current_window.resize_to(1600, 1100) # two columns from xl up
    visit new_document_path

    assert_selector "aside[data-document-form-target='preview'][data-state='hint']", text: "取引先を選ぶと"
    select "株式会社テックコープ", from: "取引先"
    assert_selector "aside[data-state='hint']", text: "明細の数量と単価を入力すると"

    fill_line 0, "開発", 160, 5_000
    assert_selector "aside[data-state='pdf'][data-renders='1']"
    assert_selector "aside iframe[data-front][src^='blob:']", visible: :all
    first_pdf = find("aside iframe[data-front]", visible: :all)[:src]

    fill_in "件名", with: "開発業務委託 (7月分)"
    assert_selector "aside[data-renders='2']"
    assert_not_equal first_pdf, find("aside iframe[data-front]", visible: :all)[:src]
    assert_not Document.exists? # previews save nothing

    click_on "下書きを保存"
    assert_text "下書きを保存しました。"
  end

  test "when the preview can't be fetched, the pane says so in the words the page handed its script" do
    book.create_business_profile!(trade_name: "山田デザイン事務所")
    page.current_window.resize_to(1600, 1100)
    visit new_document_path
    assert_selector "aside[data-state='hint']", text: "取引先を選ぶと"

    page.execute_script("document.querySelector('[data-controller=document-form]').dataset.documentFormPreviewUrlValue = '/no-such-preview'")
    select "株式会社テックコープ", from: "取引先"

    assert_selector "aside[data-state='hint']", text: "プレビューを表示できませんでした。"
  end

  test "on a narrower window there's no preview and no preview request" do
    book.create_business_profile!(trade_name: "山田デザイン事務所")
    page.current_window.resize_to(1100, 1000)
    visit new_document_path
    select "株式会社テックコープ", from: "取引先"
    fill_line 0, "開発", 160, 5_000

    assert_no_selector "aside[data-document-form-target='preview']"
    assert_selector "aside[data-document-form-target='preview']:not([data-state])", visible: :all
  end

  private

  def fill_line(index, description, quantity, unit_price, rate: nil)
    within(all(".line-fields")[index]) do
      find("input[name$='[description]']").fill_in with: description
      find("input[name$='[quantity]']").fill_in with: quantity
      find("input[name$='[unit_price]']").fill_in with: unit_price
      find("select[name$='[tax_rate]']").select rate if rate
    end
  end
end
