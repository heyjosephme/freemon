module ApplicationHelper
  # The font stylesheets a page in the current language links. Each is a list
  # of @font-face rules cut by unicode-range, so the browser fetches a slice
  # only when the page shows a character from it; what is saved here is the
  # stylesheet itself (about 30 KB compressed for each of the CJK families).
  #
  # Inter is every language's Latin and figures. Noto Sans JP is on every page
  # too: English and Chinese pages carry Japanese of their own (official terms,
  # account names, marked lang="ja"). Noto Sans SC is for Chinese pages only.
  def font_stylesheets
    stylesheets = %w[fonts/inter fonts/noto-sans-jp]
    stylesheets << "fonts/noto-sans-sc" if I18n.locale.to_s == "zh-CN"
    stylesheets
  end
end
