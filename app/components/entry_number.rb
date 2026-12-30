# frozen_string_literal: true

# An entry's 伝票番号 as both books show it: the number, which leads to the
# entry's history, with its 入力日 under it (a date in Tokyo; 記録開始前 for an
# entry from before the history, never a made-up date) and two neutral marks:
# 訂正あり when it has been corrected since it was first recorded, 後日入力
# when it was entered more than two months after its date. They inform; neither
# is an error.
class Components::EntryNumber < Components::Base
  def initialize(entry:, corrected: false)
    @entry = entry
    @corrected = corrected
  end

  def view_template
    div(class: "flex flex-col items-start gap-1") do
      a(href: journal_history_path(@entry.number), class: "#{LINK} font-medium tabular-nums") { @entry.number.to_s }
      span(class: "text-xs text-muted whitespace-nowrap") do
        if @entry.entered_on
          plain term(:date_entered)
          plain " "
          plain @entry.entered_on.iso8601
        else
          plain t(".before_history")
        end
      end
      render Badge.new(text: t(".corrected")) if @corrected
      render Badge.new(text: t(".late")) if @entry.entered_late?
    end
  end
end
