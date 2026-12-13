# frozen_string_literal: true

class Views::Documents::New < Views::Base
  def initialize(document:, clients:, copied_from: nil)
    @document = document
    @clients = clients
    @copied_from = copied_from
  end

  def view_template
    render PageHeader.new(title: "#{@document.kind_label}の作成", back_path: @copied_from ? document_path(@copied_from) : documents_path)
    if @copied_from
      p(id: "copy-note", class: "mb-4 max-w-4xl text-sm text-muted") do
        "#{@copied_from.number} の複製です。日付と「◯月分」などの月の表記を1か月進め、番号は次の空き番号にしてあります。数量を確かめて保存してください（保存するまで何も記録しません）。"
      end
    end
    # 複製 starts on the first line's quantity: type the hours, press Enter.
    render Views::Documents::Form.new(document: @document, clients: @clients, focus_quantity: @copied_from.present?)
  end
end
