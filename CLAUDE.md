# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Common Commands

```bash
bin/setup              # First-time setup (installs gems, prepares DB, starts server)
bin/dev                # Start dev server (Rails + Tailwind watcher via foreman)
bin/rails test         # Run unit/integration tests (test:prepare builds Tailwind first)
bin/rails test test/services/income_tax_calculator_test.rb      # Run a single test file
bin/rails test test/services/income_tax_calculator_test.rb:14   # Run a single test by line number
bin/rails test:system  # Run system tests (needs Chrome for the JavaScript ones)
bin/rubocop            # Lint (rubocop-rails-omakase style)
bin/rubocop -a         # Lint with auto-correct
bin/ci                 # Full local CI: setup, rubocop, bundler-audit, importmap audit, brakeman, tests, system tests, seed test
bin/rails revenues:import FILE=sales.csv          # Bulk-import revenues from a CSV (dry run; add COMMIT=1 to save)
bin/rails expenses:import FILE=expenses.csv       # Same for expenses
bin/rails receipts:eval [DIR=eval/receipts] [MODEL=...]   # Score receipt extraction on a folder (real API calls; needs FREEMON_ANTHROPIC_API_KEY)
bin/freemon setup | bin/freemon | bin/freemon backup [DIR] | bin/freemon restore DIR   # The user's personal instance (see below)
```

`bin/brakeman` is the stock Rails binstub, which prepends `--ensure-latest`: it exits 5 whenever a newer Brakeman has been released, even with zero warnings. Fix with `bundle update brakeman`; `bundle exec brakeman` scans without the version gate. GitHub Actions (`.github/workflows/ci.yml`) runs the same checks on every branch push.

## Architecture

**Rails 8.1 on Ruby 4.0** with SQLite for everything (no Redis, no Node/npm).

### View Layer: Phlex (not ERB)

Views and components are Ruby classes using Phlex, not ERB templates. ERB is only used for the layout (`app/views/layouts/application.html.erb`) and mailer templates.

- **`Components::Base`** (`app/components/base.rb`) — base for reusable UI components, inherits `Phlex::HTML`. Includes Rails route helpers. In development, injects HTML comments before each component for debugging.
- **`Views::Base`** (`app/views/base.rb`) — base for page views, inherits `Components::Base`. Has Phlex fragment caching enabled.
- Controllers render views explicitly, passing everything as keyword args: `render Views::FiscalYears::Show.new(fiscal_year: @fiscal_year, reserve: ...)`.
- `Components` extends `Phlex::Kit`, so `Button(...)` works inside Phlex classes, but the codebase convention is `render Button.new(...)` (bare constant, no `Components::` prefix).
- Autoloading: `Views` module loads from `app/views/`, `Components` from `app/components/` (configured in `config/initializers/phlex.rb`).
- Format yen with the `MoneyDisplay` component (or `ActiveSupport::NumberHelper`). Don't add `helpers.` calls: phlex-rails 2.4 deprecates `helpers` and its next minor release removes it (the Gemfile's `~> 2.4` allows that release). The existing `helpers.number_to_currency` calls in index views predate this.
- Charts are server-rendered with no JS library: `Components::Charts::MonthlyCashflow` is a `Phlex::SVG` (not a `Components::Base`; the dashboard draws a short one with `height:`, `cumulative: false` and `current_month:`), `Components::Charts::ProportionBars` is plain HTML bars.

### Asset Pipeline

- **Propshaft** (not Sprockets)
- **Tailwind CSS v4** via `tailwindcss-rails` gem (standalone CLI, no npm). CSS-first config: the entry point `app/assets/tailwind/application.css` is `@import "tailwindcss";` plus the design tokens below, and there is no `tailwind.config.js`. Tailwind only emits classes it finds verbatim in source, so build class strings from complete literal class names and use inline `style` for computed values (see `ProportionBars`).
- **Design tokens**: `application.css` defines colour roles as CSS variables on `:root` and exposes them through `@theme inline`. Views use role classes only, never palette shades (`bg-white`, `text-gray-500`, `bg-indigo-600`) or hex colours:
  - surfaces `bg-canvas` (page), `bg-surface` (cards, inputs), `bg-sunken` (hover, total rows), `border-line`, `border-line-strong` (input edges);
  - text `text-ink`, `text-muted`, `text-subtle`;
  - brand `primary` (petrol teal), with `-hover`, `-soft`, `-line` and `text-on-primary`;
  - status `positive`, `negative`, `warning`, `info`, each with `-soft` (background) and `-line` (border). Income and refunds are positive, expenses and tax to pay negative, and expense flags (要領収書, 非インボイス, 資産？) warning.
  - `font-display` (Mincho) is for page titles and headline figures; everything else is `font-sans` (Hiragino). Both are system fonts, so the app makes no outside requests. Amounts get `tabular-nums`.
  - Cards have a border and no shadow. The SVG chart colours with `fill-*` / `stroke-*` role classes, because `var()` doesn't work in SVG presentation attributes.
  - `Components::Base` holds the class strings for hand-built controls (`INPUT`, `LABEL`, `LINK`, `CHECKBOX`), and `Button.classes(variant:, size:)` styles `f.submit` and `button_to`.
- **JavaScript** via import maps only (`importmap-rails`). Controllers in `app/javascript/controllers/`. No webpack/esbuild/bundler.
- **Hotwire**: Turbo + Stimulus included

### Database-Backed Infrastructure (Solid Trilogy)

No external services needed. In **production**, all backed by SQLite, each in its own database file (`storage/production{,_cache,_queue,_cable}.sqlite3`):
- **Solid Cache** — `Rails.cache`
- **Solid Queue** — Active Job backend (runs inside Puma via `SOLID_QUEUE_IN_PUMA=true` in production). `db/queue_schema.rb` predates the optional batch tables added in Solid Queue 1.7, which 2.0 will require (`bin/rails solid_queue:update` adds the migration).
- **Solid Cable** — Action Cable adapter

Development and test use a single SQLite file and Rails' simple adapters instead (dev: `memory_store` cache, async jobs and cable; test: `null_store` cache, test adapters).

**Active Storage** uses the Disk service in every environment (`storage/`, or `STORAGE_DIR` when set; `tmp/storage` in test).

### Domain: Japanese Freelancer Tax & Bookkeeping

Everything except the chart of accounts, the 定期経費 templates and 請求書・領収書 (with their clients and the business profile) is scoped to a `FiscalYear` (one per calendar year; `filing_type` is 青色65 / 青色10 / 白色) and nested under `fiscal_years` in the routes. Reports and analysis pages are member routes on it.

`/` redirects to `FiscalYear.home` (this year, else the most recent earlier year, else the latest), and the sidebar's year menu switches years. The app runs on Tokyo time (`config.time_zone`), so "this year" turns over at midnight JST. From January to March, this year's and last year's dashboards link to last year's open 確定申告 (`FiscalYear#open_filing_deadlines`).

Navigation is `Components::Sidebar`: a column on the left from `lg` up, a top bar with one scrolling row of links below that. Its links point into the year being viewed (`@fiscal_year`), or `FiscalYear.home` on pages outside a year (請求書・領収書, 取引先, 事業者情報, 定期経費, 勘定科目, the year list), and it marks the current page from `request.path`. Every link is an icon plus its label: `Components::Icon.new("house", class: "h-4 w-4")` draws one of the Lucide shapes copied into `Components::Icon::SHAPES` (a `Phlex::SVG`, coloured by the surrounding text; add a shape there to use a new icon). Reports and analysis pages are reached only from there. Its last link, ソースコード, goes to `config.x.source_url` (`SOURCE_URL`, default the GitHub repo): the app is AGPL-3.0, which wants network users offered the source. Entry forms are a narrow column (`max-w-2xl`); the 請求書 form is wider (`max-w-4xl`) for its line items, on a wide page (`@wide_layout`) that leaves room for its PDF preview.

The year dashboard (`Views::FiscalYears::Show`) is built for someone who comes back every week or month to enter a batch, in this order:
- **Year summary** (`#year-summary`): 事業利益 on the left, which is `FiscalYear#business_profit` (売上 − 経費 按分後, before 消費税 as 租税公課 and 青色申告特別控除) with a meter towards the optional `business_profit_target` set on the year's 設定 form; on the right 売上, 経費 (按分後) and the 納税準備 total, over a twelve-month chart of cash in and out (`CashflowReport#months`, so 実額) that marks the month in progress.
- **Catch up** (`#catch-up`): the latest 経費 and 売上 dates entered, the 定期経費 bills that are due and not yet recorded (below), finished months with no 売上 (from the first month that has any; only for this year, or last year while its 確定申告 is open), and in-person expenses with no receipt attached.
- **Entry**: the 経費 quick-add row with the latest eight expenses under month headings, beside the latest three 売上. After an expense is added from the dashboard, `flash[:entry_date]` keeps the quick-add row on that date and focuses 内容 for the next one.
- The once-a-year 給与所得 and 所得控除.

Expense and revenue forms opened from it carry `return_to=dashboard` (whitelisted in the `ReturnsToDashboard` controller concern), so saving or cancelling goes back to the dashboard instead of the list. New entries default to today in the current year (`FiscalYear#default_entry_date`). Revenue rows, there and in the revenue list, have 複製: `revenues#new?from_revenue=ID` fills a form with the same client and amount a month later (`Revenue#next_month_date`, which keeps month-end at month-end, via `MonthShift.date`), in that month's fiscal year (`#next_month_fiscal_year`; no link until next year has been started). The link targets the empty `<turbo-frame>` under the revenue, and for that frame request `new` renders just an inline row (`Views::Revenues::CopyRow`). The amount starts selected, so Enter saves it as is; Esc or キャンセル closes the row (`inline_form_controller.js`). The form targets `_top`, so saving reloads the page. Without JavaScript the link opens the full form. Nothing is saved until the form is submitted.

**Core models:** `FiscalYear` → `SalaryIncome`, `Revenue`, `Expense`, `Deduction` (tax data), `JournalEntry` → `JournalEntryLine` (bookkeeping), `Account` (chart of accounts), `RecurringExpense` (定期経費 templates), `BusinessProfile`, `Client`, `Document` → `DocumentLine` (請求書・領収書, below). `Revenue#amount` is the whole tax-included sale; `Revenue#withholding_tax` (default 0, at most the amount) is the 源泉徴収税額 the client kept back and paid to the tax office, and `#received_amount` is the difference. Sales figures (`FiscalYear#total_revenue`, `business_profit`, 消費税, the dashboard's 売上) use the whole amount; only `CashflowReport` and the journal's 売掛金 use what was received. It's an optional field on the revenue form, shown in the list only when non-zero, copied by 複製 (the inline row shows the field only then), and an optional 源泉徴収 column in the CSV import. Uploaded documents: `Revenue has_many_attached :invoices`, `Expense has_many_attached :receipts`. Assigning to a `has_many_attached` replaces the whole collection, so edit forms resubmit every kept file's `signed_id` through `Components::AttachedFiles` (checked checkboxes; unchecking one deletes that file). `Expense#invoice_eligible` has three values: true, false, or nil when the user doesn't track it (fine under 簡易課税 and 2割特例). It defaults to nil, so nothing is credited by accident. Only true earns 本則課税's input tax credit. `invoice_eligible?` is false for nil too, so compare with `== false` where "no invoice" and "unset" must differ (the expense list only flags the former). `Expense#purchase_channel` is `in_person` (default) or `online`; online purchases get e-receipts by email, so `receipt_missing?` only flags in-person expenses without an attached receipt. `Expense#category` maps to an expense account through `JournalEntrySync::CATEGORY_ACCOUNT_MAP` (`office`, labelled 家賃・事務所, posts to 地代家賃; `utilities` to 水道光熱費; `entertainment` to 接待交際費, an account a migration added to existing databases). `Expense::CATEGORY_LABELS` lists categories in display order, which isn't the enum's integer order (`utilities` is 7).

**Two expense figures — don't mix them up:** `Expense#amount` is the full tax-included amount paid; `#deductible_amount` applies 家事按分 (`business_ratio`). Tax calculations use the 按分後 figure (`FiscalYear#total_expenses`); `CashflowReport` uses the full amount (実額), and for sales the amount received (less 源泉徴収); journal entries debit the deductible part to the expense account and the personal part to 事業主貸 (190).

**Consumption tax as an expense (租税公課):** revenue and expenses stay tax-included (税込経理方式), so the 消費税 a year owes is deductible. The amount is `FiscalYear#consumption_tax_payable` (`ConsumptionTaxCalculator`'s `:payable`: the cheapest method, never negative, the same figure the reserve page uses). Each year's `consumption_tax_timing` says when it's deducted: `accrued` (未払計上, the default: in that year) or `when_paid` (納付時: in the following year). `FiscalYear#consumption_tax_expense` is what a year deducts, its own if accrued plus last year's if that was `when_paid`, so each year's tax counts exactly once. `IncomeTaxCalculator` subtracts it (and so 住民税 / 国保 follow); `total_expenses` and the dashboard's `business_profit` don't include it (the user's choice). The setting is on the year's 設定 form and new years copy the latest year's.

**Assets (設備・資産):** an expense's `kind` is `ordinary` (経費) or `asset`. An asset's `accounting_method` is `immediate_expense` (under ¥100,000), `small_asset_special` (少額減価償却資産の特例: ¥100,000 to under ¥400,000, or under ¥300,000 if bought before 2026-04-01, see `Expense#small_asset_limit`; 青色申告 only, ¥3,000,000 a year, with the amount used shown on the 減価償却 page), `lump_sum_3_year` (¥100,000 to under ¥200,000) or `normal_depreciation` (定額法 over `useful_life`, prorated by month, down to ¥1). A blank method is suggested from the amount and filing type, and the thresholds are `Expense` constants. `Expense#write_off_schedule` (year → amount before 家事按分) is the single source for all three consumers:
- the tax side: `FiscalYear#total_expenses` counts this year's share of assets from earlier years too, via `depreciable_assets`;
- the journal entries;
- the 減価償却費の計算 report (`/fiscal_years/:id/depreciation`).

**償却資産税 (`FixedAssetTaxEstimator`, `/fiscal_years/:id/fixed_asset_tax`):** year N's page estimates the 年度 N+1 tax on the assets held on January 1st of N+1 (declared by January 31st). Declared assets are `Expense.fixed_asset_taxable`: 少額特例 and 定額法 assets other than software, from any year; under-¥100,000 and 一括償却 assets are exempt. Each is valued from its full cost (before 家事按分) by its `useful_life` and the 減価率 table (half a year's rate at the first assessment, 5% floor), so 少額特例 assets keep an optional `useful_life`, and those without one are flagged and left out. The 免税点 is ¥1,800,000 from the 2027 assessment (¥1,500,000 before) and the rate 1.4%. It's an estimate only: nothing posts to the journal, the reserve doesn't include it, and there's no disposal date, so assets stay on the list forever.

**Recurring expenses (定期経費):** a `RecurringExpense` holds an expense's details (category, 按分, channel, invoice) and an optional amount (blank: it varies and is typed in each time). It falls due every `interval_months` (1, 2 or 12) on `starts_on`'s day, clamped to the month's end by `Date#>>`, until `ends_on`.
- Nothing records itself. There's no scheduled job (`bin/freemon` only runs while started) and nothing writes on GET (Turbo prefetches links on hover). `RecurringExpense.pending_in(year)` lists the bills due through the end of this month with no expense and not in `skipped_months`; the dashboard shows them with 登録 and スキップ (one form per row, スキップ via `formaction`), plus まとめて登録 for the fixed amounts.
- 登録 saves an ordinary `Expense` in that date's fiscal year (`#expense_for`), linked by `recurring_expense_id` and `recurring_month`, which are unique together so a month is recorded once. Deleting the expense puts the month back on the list.
- Editing a template never touches recorded expenses; deleting one unlinks them. Skipped months are undone by unchecking them on the edit form, like `AttachedFiles`.
- Templates default to `online`, so bills aren't flagged 要領収書, and recorded bills skip the 10万円以上 asset hint (`Expense#high_value?`).

**Invoices and receipts (請求書・領収書):** `BusinessProfile` (事業者情報, one row: `BusinessProfile.instance`), `Client` (取引先) and `Document` → `DocumentLine` span years, like 定期経費. A `Document` is an `invoice` or a `receipt`, and goes `draft` → `issued` → `void`.
- **事業者情報** is a singular resource (`/business_profile`): `show` lists the saved details with 編集, or renders the form itself while nothing is saved (no redirect); saving returns to it. The empty 請求書・領収書 list asks only for what's still missing (the profile, then a client).
- **Amounts** come from `DocumentTotals` (`Document#totals`), in integer yen. A line is `quantity` (decimal, two places) × `unit_price`, rounded down; its optional `unit` (単位: free text, with `DocumentLine::UNIT_SUGGESTIONS` offered through a `<datalist>`) is only printed. 消費税 is worked out once per tax rate on that rate's total and rounded down, added on top of tax-exclusive prices or taken out of tax-inclusive ones (`tax_inclusive`). 源泉徴収 (`withholding`) is 10.21% of the tax-exclusive total up to ¥1,000,000 and 20.42% above, in basis points; `amount_due` is `total` minus it. The form's live totals (`document_form_controller.js`) repeat this arithmetic for display only.
- **支払条件** (`Client#payment_terms`, optional: 当月末 / 翌月末 / 翌々月末 / 発行日から30日) fills a 請求書's 支払期限 from its issue date (`Client#due_date_for`). The server does it when a new form is built with a client (`documents#new?client_id=`, the 請求書を作成 link in the client list); `document_form_controller.js` repeats the rules when the client or issue date changes, reading the terms from `data-payment-terms` on the client `<option>`. The browser only writes the field while it's empty or still holds a value it filled in, so a typed date is never replaced.
- **Numbers** are `INV-2026-001` / `REC-2026-001`: `Document.next_number(kind, year)` follows the highest sequence for that kind and issue year. They're editable and unique per kind.
- **Issuing** (`Document#issue!`) needs a saved profile. It copies the client's name, 敬称 and address onto the document (`recipient_*`, read through `#recipient`), so later edits to the client don't change it, and attaches the PDF (`has_one_attached :pdf`). From then on the content is locked: `Document` rejects changes to anything but `status` and `revenue_id`, `DocumentLine` raises `ReadOnlyRecord`, and only drafts can be deleted. Create issued documents with `issue!`, never `status: :issued` with lines.
- **PDF** (`DocumentPdf`, Prawn + prawn-table): A4, with what a 適格請求書 needs; without a 登録番号 it's a plain 請求書. The font is `vendor/fonts/BIZUDPGothic-Regular.ttf` (OFL, licence beside it), the only weight; `heavy` thickens it with a stroke. It's TrueType on purpose: Prawn subsets it to about 30 KB a document, where a CFF OpenType font (Noto Sans JP's `.otf`) embeds 500 KB. `documents#pdf` sends the stored copy, or renders on request for drafts (watermarked 下書き) and in the demo.
- **Live preview**: on the new/edit pages the form has the real PDF beside it from `xl` up (`Views::Documents::Form#preview_pane`; narrower screens have no preview). `documents#preview` (`POST /documents/preview`) builds an unsaved `Document` from the form's params and returns `DocumentPdf`'s output with the 下書き watermark. It never saves or validates, so it writes nothing and takes no number; saved lines' ids are dropped, and rows ticked 削除 or without a numeric quantity and price are left out. While there's no 事業者情報, client, issue date or usable line it answers 422 with a plain-text hint (`PREVIEW_HINTS`) that the pane shows instead. `document_form_controller.js` asks 500 ms after the last change, aborts the request in flight, sends the layout's CSRF token in `X-CSRF-Token` (the form's own token is per-action) and drops `_method`, then loads the blob into the back one of two stacked iframes and brings it forward on `load`, so the pane doesn't flash. `#toolbar=0` hides the viewer's toolbar in Chrome, Edge and Firefox; Safari ignores it. A render takes about 60 ms, of which opening the font is under 1 ms, so nothing is cached. The pane is `hidden` until the controller sets `data-preview=on` on the wrapper, which is what switches the two-column grid on, so without JavaScript the form is as before. These pages set `@wide_layout`, which widens the layout's `max-w-5xl` column.
- **Rate limits**: `preview` has its own (30 a minute per IP, in every mode, `name: "preview"`) and opts out of the demo's limit on writes through `own_rate_limit?`, so typing can't use up the allowance for saving. Limits count in `Rails.cache`, which is a `null_store` in test, so tests don't exercise them.
- **売上として登録** (`Document#register_revenue!`) is the only way a document reaches the books: a `Revenue` for `totals.total` (tax-inclusive, before 源泉徴収) with `totals.withholding_tax` as its `withholding_tax`, on the issue date, in that date's fiscal year, with a copy of the PDF in its `invoices` (a second blob, so unchecking it there leaves the issued copy). It raises `MissingFiscalYear` rather than creating the year. `documents.revenue_id` is the link (`Revenue has_one :document, dependent: :nullify`), so deleting the Revenue makes the document registrable again. A document can't be voided while it has a Revenue.
- `DocumentTotals` uses the general 報酬・料金 formula only (NTA タックスアンサー No.2795, and No.6929 for the tax-exclusive base when 消費税 is shown separately). Categories with their own formula (司法書士, 外交員, ホステス, 賞金) aren't modelled; the Revenue's 源泉徴収税額 can be typed in by hand for those. The PDF's headline amount is labelled (税込・源泉徴収後) when anything is withheld.
- A 領収書 can be started from an issued 請求書 (`documents#new?from_document=ID`, `Document.receipt_from`), linked by `source_document_id`.
- **複製** (`documents#new?copy_from=ID`, `Document.copy_of`; on the document page and every list row, for either kind and any status) opens next month's copy as a new draft and saves nothing until submitted. Client, lines, tax settings and notes are copied; the number is the next free one; 発行日, 取引日 and 支払期限 move a month later (a source without a 支払期限 uses the client's 支払条件); and months written in 件名, 但し書き and line descriptions advance. `MonthShift` (`app/models/month_shift.rb`) holds both rules: `.date` keeps month-end at month-end (`Revenue#next_month_date` uses it too), and `.text` rewrites only `YYYY年N月`, `N月分` and `N月度` (rolling the year when it's written, keeping full-width digits and zero padding) and leaves every other 月 alone, including a month after an era or two-digit year. The form opens with the first line's 数量 focused and selected (`autofocus` plus `document_form_controller.js`), so typing the hours and Enter saves it.
- Existing `Revenue#client_name` stays free text and doesn't refer to `Client`.

**Receipt extraction (`ReceiptExtraction`, `app/services/receipt_extraction/`):** a photo or PDF of a 領収書 in, structured data for an `Expense` out. Service and evaluation harness only: there's no UI, and nothing calls it but the eval task. The review screen comes next.
- **Opt-in, and the app's only call to an outside service.** `ReceiptExtraction.enabled?` needs `FREEMON_ANTHROPIC_API_KEY` and is always false in the demo. The variable is the app's own on purpose: an `ANTHROPIC_API_KEY` exported for other tools, or an `ant auth login` session, doesn't switch it on (the key is passed to the client explicitly). `bin/freemon` prints a line at start when it's on. `test_helper.rb` deletes the variable, and tests use `FakeProvider` (`test/support/receipt_extraction_helper.rb`) or `ReplayProvider`; only `receipts:eval` makes real calls.
- **Stage 1, `Normalizer`:** type by content (Marcel), never by extension. Images (JPEG, PNG, WebP, HEIC) are turned upright by EXIF, shrunk to 2,576 px on the long edge (what current Claude models read natively), flattened onto white and saved as JPEG with EXIF dropped, through `ruby-vips`. PDFs go untouched (the API reads them as documents); `pdf-reader` counts pages. It rejects (`Rejected#code`) only `empty`, `too_large` (20 MB), `unsupported_type`, `too_small` (long edge under 600 px), `unreadable`, `encrypted_pdf` and `too_many_pages` (over 5). No quality judgement. `ruby-vips` is `require: false` and loaded here, so the app boots without libvips.
- **Stage 2, a provider:** anything answering `name`, `model`, `effort` and `extract(input, prompt:, schema:)` with a `ReceiptExtraction::Response`. `AnthropicProvider` makes one Messages API call with `Schema::PROMPT` and `Schema::JSON_SCHEMA` as a strict output format (`output_config.format`). Model and effort come from `RECEIPT_EXTRACTION_MODEL` (default `claude-opus-5-5`) and `RECEIPT_EXTRACTION_EFFORT` (default `medium`). The output is `image_type` (receipt / invoice / not_a_receipt / unreadable) and an array of receipts, each with the date and total both as printed and parsed, vendor, 登録番号, `tax_lines` (rate 10 / 8 / none with tax-inclusive `amount` and `tax`), payment method, description, and a separate `suggestion` (category and reason: the model's guess, never mixed with the facts). Unreadable fields are null. Every property is required and nullable ones use type arrays, because strict output allows at most 16 nullable properties (10 are used) and no numeric constraints. Bump `Schema::PROMPT_VERSION` when the prompt or schema changes.
- **Stage 3, `Checker`:** deterministic, no second model. Each of `date`, `vendor_name`, `registration_number`, `total`, `tax_lines`, `payment_method`, `description` and `duplicate` gets `{status, reason}` with status `ok`, `suspect` or `missing` (null from the model). The date is re-read from its printed text by `JapaneseDate.candidates` (西暦, 令和/平成/昭和, `R8.12.3`; a two-digit year gives both the 20YY and 令和 readings) and must match, not be in the future, and be under three years old. The total is re-read from its printed text. Each rate's tax must be within ¥2 of `amount × rate / (100 + rate)` and the amounts must sum to the total. 登録番号 is T + 13 digits after NFKC. `duplicate` is an `Expense` with the same date and amount. It can't catch a plausible wrong vendor, or a digit misread the same way in the printed text and the value.
- **`Pipeline`** runs the three and returns an unsaved `ReceiptScan`: `extracted`, `rejected` (stage 1, no call made) or `failed` (provider error, or a `stop_reason` other than `end_turn`, since a refusal or cut-off answer isn't bound by the schema). `ReceiptExtraction.scan!` saves it with the untouched original attached (`has_one_attached :original`). `ReceiptScan` keeps the raw response, model, effort, prompt version, tokens and duration; each receipt in the array is a `ReceiptScanItem` with `extracted` (as returned) and `checks`. `confirmed`, `confirmed_at` and `expense_id` (nullified by the database when the expense is deleted) are there for the review screen and unused so far. Nothing is thrown away: corrections will become evaluation data.
- **Eval (`receipts:eval`, `Evaluation`, `EvaluationReport`):** runs every file in a folder (default `eval/receipts/`, gitignored apart from its README and example CSV) and scores the labelled cells of `ground_truth.csv`: a blank cell is unlabelled, `-` means the field must be empty, a repeated file name is the next receipt in that file. The vendor matches loosely (company words and spaces dropped, either name containing the other). The headline is how many wrong fields stage 3 flagged, with the unflagged ones listed first, and how many correct fields it called suspect. Runs are saved to `eval/runs/` with raw responses; `REPLAY=run.json` re-scores one through `ReplayProvider` without calling the model, and `receipts:compare A= B=` sets two side by side. The eval writes nothing to the database and skips the duplicate check. Its tests use `test/fixtures/files/receipt_eval/` (`responses.json` is the replayed model).
- **Not handled:** a mixed-rate receipt has an amount per rate, but `Expense` has a single `amount` and one `invoice_eligible`, so the review step will have to decide what a 10% + 8% receipt becomes. Also no model-reported confidence, no second model, no OCR, no cropping or splitting of multi-receipt photos.

**Double-entry bookkeeping (複式簿記):** Revenue/Expense `after_save` callbacks rebuild their journal entries via `JournalEntrySync`, which posts to hard-coded account codes:
- `102` 普通預金, `103` 売掛金, `190` 事業主貸, `401` 売上高, plus `CATEGORY_ACCOUNT_MAP`. A revenue credits 売上高 with the whole amount and debits 売掛金 with what the client pays; any 源泉徴収税額 is debited to 事業主貸 instead (it's the owner's income tax, paid on their behalf);
- for 消費税: `202` 未払金, `501` 租税公課;
- for assets: `150` 工具器具備品, `151` 一括償却資産, `152` ソフトウェア, `511` 減価償却費.

How assets post:
- 少額特例 goes straight to 減価償却費.
- Lump-sum and depreciated assets get a purchase entry to their asset account, then a year-end 減価償却費 entry (private share to 事業主貸) in every `FiscalYear` that exists. A year created later posts its share (`FiscalYear` after_create). So `Expense has_many :journal_entries`; `Revenue` still has one.

How 消費税 posts: the `FiscalYear` is the source of its own entries, reposted whenever one of its revenues or expenses is saved or deleted and when a year is saved. Accrued: 租税公課 / 未払金 on 12/31, then 未払金 / 普通預金 on the following 3/31. When paid: 租税公課 / 普通預金 on the following 3/31. The 3/31 entry belongs to the following year and waits until that year exists.

The accounts come from `db/seeds.rb`, plus a migration that added the asset ones to existing databases. Sync is skipped entirely while no accounts exist (`if Account.any?`). Manual journal entries are also supported. Accounting method: 税込経理方式 (tax-inclusive).

**Financial reports** (computed from journal entries): 仕訳帳 (Journal), 総勘定元帳 (General Ledger), 損益計算書 (P&L), 貸借対照表 (Balance Sheet). The P&L and B/S aggregation lives in the view classes (`Views::FiscalYears::IncomeStatement`, `BalanceSheet`), not in services.

The B/S carries asset, liability and equity balances over from earlier years; 事業主貸/事業主借 count this year only, and 元入金 is computed from earlier years (there's no account for it). There are no opening balances or receivable collections yet, so 普通預金 can go negative and 売掛金 only grows.

**Tax services** (`app/services/`) read Revenue/Expense/Deduction directly; journal entries are a parallel bookkeeping layer.
- `IncomeTaxCalculator` — the root calculation; returns a Hash. Tax already paid is `:salary_tax_withheld` (`SalaryIncome#tax_withheld`) plus `:revenue_tax_withheld` (`FiscalYear#revenue_withholding_tax`), summed in `:tax_withheld` and taken off `:total_tax` to give `:final_tax` (negative is a refund); the 税額計算 page shows the two parts on their own lines. The `extra_income_deductions:` / `extra_business_expenses:` kwargs model hypothetical contributions.
- `ConsumptionTaxCalculator` — 本則課税 / 簡易課税 / 2割特例, recommends the cheapest.
- `ResidentTaxEstimator`, `HealthInsuranceEstimator` — 住民税 / 国保 概算. They take an `IncomeTaxCalculator` result hash, not a `FiscalYear`. Rates are tunable constants (国保 defaults model 東京23区, ~2024).
- `FixedAssetTaxEstimator` — 償却資産税 概算 (above); not part of the reserve.
- `TaxReserveEstimator` — sums all four into "how much to set aside"; drives the dashboard banner and the `tax_reserve` page. Its 所得税 is `:final_tax`, so withholding comes off there once; a refund counts as 0 rather than reducing the other three. 住民税 and 国保 are on income, which withholding doesn't change.
- `TaxSavingSimulator` — compares `:total_tax` (before withholding, which cancels out), and re-runs the calculators with hypothetical 小規模企業共済 / iDeCo contributions (所得控除: lowers income and resident tax, not 国保) and 経営セーフティ共済 (必要経費: also lowers 国保).
- `CashflowReport` — monthly in/out plus by-client and by-category breakdowns, at full amounts (see above); cash in is `Revenue#received_amount`. The dashboard's chart uses it, so a month's bar can be below that month's 売上.

**Bulk import:** `RevenueImport` (日付, 取引先, 金額, optional 源泉徴収) and `ExpenseImport` (behind `bin/rails revenues:import` / `expenses:import`, both in `lib/tasks/import.rake`) read hand-made CSVs in UTF-8 or Shift_JIS; examples are in `test/fixtures/files/`. They share `CsvImport`, which checks every row before saving anything, saves all-or-nothing, files each row under the fiscal year of its date, and skips rows identical to an existing record (each subclass's `IDENTITY`), so re-running a file is safe. Subclasses declare `MODEL`, `IDENTITY` and `COLUMNS` (header aliases, required or optional) and implement `#attributes_for`.

**Tax rules are mostly not year-aware:** brackets, deductions, rates and the asset thresholds are constants in each class (e.g. `IncomeTaxCalculator::BASIC_DEDUCTION`, `SalaryIncome::DEDUCTION_BRACKETS`, `Expense::IMMEDIATE_LIMIT`) and apply to every fiscal year. The exceptions are the 少額特例 limit (by purchase date) and the 償却資産税 免税点 (by 年度). 基礎控除 is also hard-coded as `480_000` in `Views::Deductions::Index`.

**Money:** All amounts are integer yen (columns and return values). Tax extraction: `amount * 10 / 110` (multiply first). Taxable income rounded down to nearest ¥1,000. The older calculators multiply by float rates and truncate with `.to_i`; the newer estimators use integer percent / basis points so results are exact — prefer that for new code. Display percentages are floats rounded to 1 dp.

`MVP_concept.md` is the original product brief. It targets a React app (ignore the stack), but its tax rules are the spec the services implement.

### Testing

- **Minitest**, parallelized with `number_of_processors` (Rails only forks workers once there are ≥50 tests)
- **No fixture files exist** (`fixtures :all` is configured but loads nothing). Tests create records inline in `setup`, by convention `FiscalYear.create!(year: 2099, ...)`. Service tests assert exact yen amounts with the arithmetic in comments.
- Most tests don't load seeds, so whether `JournalEntrySync` runs depends on leftover DB state. A fresh test DB (GitHub Actions, parallel workers) has no `Account` rows and the `Account.any?` guard skips sync, but `bin/ci`'s seed step leaves the seeded accounts in `storage/test.sqlite3`, so later local runs do sync. Tests of journal entries or the P&L/B/S load the chart of accounts with `load Rails.root.join("db/seeds.rb")` in `setup` (its sample data loads only in development and the demo), as `journal_entry_sync_test.rb` and `depreciation_test.rb` do.
- **System tests** (`test/system/`) inherit `ApplicationSystemTestCase` (Selenium + headless Chrome by default). Tests that don't need JavaScript opt into `driven_by :rack_test`, which submits forms exactly as rendered without a browser; most do. The others run in Chrome: `year_switcher_test.rb`, `asset_fields_test.rb`, `revenue_copy_test.rb` and `document_form_test.rb` (which resizes the window for the preview and puts it back in `teardown`).
- PDF tests read the text with `pdf-reader`, one run at a time (`PageTextReceiver#runs`); `Page#text` rebuilds the layout by position and garbles the columns. Upload fixtures live in `test/fixtures/files/`.
- The receipt normaliser's tests need libvips with HEIC support (`brew install vips`; the workflow's `test` job installs `libvips42t64` and `libheif-plugin-libde265`). The Docker image's `libvips` already reads HEIC.
- Date-dependent behavior is tested with `travel_to` (see `test/integration/current_year_test.rb`).

### Personal instance (`bin/freemon`)

The user keeps their real books in a separate local instance, not in development: `bin/freemon` runs the app in **production mode** with data in `FREEMON_HOME` (default `~/Library/Application Support/Freemon`: `storage/` for the SQLite databases and uploads, plus the secret key and TLS certificate), served at https://freemon.localhost:4443. **Never read or change that data unless the user asks**; it holds their real finances. Development data stays sample data.

- `STORAGE_DIR` relocates the production databases (`config/database.yml`) and the Disk service root (`config/storage.yml`); unset, both stay in `storage/` as before.
- `FREEMON_HOST`, set only by `bin/freemon`, makes `config/environments/production.rb` accept just that host (blocking DNS rebinding; the app has no login), force SSL, and serve assets live via Propshaft (`config.assets.server`) so nothing is precompiled into the repo's `public/assets`, which would shadow development's assets.
- `config/puma.rb` binds `ssl://127.0.0.1` when `SSL_CERT_PATH` is set (certificates come from mkcert). The launcher runs Puma directly, because `rails server` binds 0.0.0.0 outside development.
- `bin/freemon COMMAND` passes any other command to `bin/rails` with the instance's environment. Production is a protected environment, so Rails refuses `db:reset`, `db:drop` and the like there.
- `Freemon::Backup` (`lib/freemon/backup.rb`, behind `freemon:backup DIR=` / `freemon:restore FROM=`) snapshots the primary database with `VACUUM INTO` plus the upload folders; cache, queue and cable databases are rebuildable and skipped.

### Public demo (`DEMO_MODE`)

The Kamal deployment is a public demo with sample data only; real books never go on a server. `DEMO_MODE` sets `config.x.demo` (`Freemon::Demo.enabled?`, `lib/freemon/demo.rb`), which is forced off when `FREEMON_HOST` is set, and `bin/freemon` also unsets `DEMO_MODE`.

- `Freemon::Demo.seed_sample_data` is the sample data for both the demo and development's seeds. It follows today's date: last year complete (with one asset of each depreciating method), this year up to last month, so this month's 定期経費 wait on the dashboard.
- `DemoResetJob` runs nightly at 4am JST (`config/recurring.yml`, inside an ERB condition so it's only scheduled in the demo) and calls `Freemon::Demo.reset!`: delete every domain table, reload the seeds. `reset!` raises `NotDemoError` outside demo mode. Keep all three guards, because `bin/freemon` runs real data in production with Solid Queue on.
- No uploads: the forms hide the file fields, the controllers drop `receipts` / `invoices` params, and Active Storage's routes aren't drawn (`config.active_storage.draw_routes`). Issuing a 請求書 stores no PDF either; it's rendered on each request.
- The sample data includes a business profile, two clients, last month's issued 請求書 (linked to that month's sale) and a draft, and `reset!` clears those tables too.
- The layout shows `#demo-banner`, non-GET requests are rate-limited (60 a minute per IP), and `assume_ssl` / `force_ssl` are on for Kamal's proxy.
- Tests switch it on with `Rails.configuration.x.demo = true` and back off in `teardown`.

### Deployment

Kamal 2 with Docker, deploying the public demo above (`DEMO_MODE: true` in `config/deploy.yml`). Single-server SQLite setup. Production data persisted in `freemon_storage:/rails/storage` volume; this holds the SQLite databases *and* Active Storage uploads. Thruster wraps Puma in production. `bin/docker-entrypoint` runs `db:prepare` on boot. `config/deploy.yml` still has the generator's placeholder server (`192.168.0.1`) and registry (`localhost:5555`), and its `proxy` block (TLS and hostname) is still commented out.

## Style

- Linting: `rubocop-rails-omakase` (no custom overrides)
- Use `# frozen_string_literal: true` in new Ruby files (matches existing convention in app and test code)
- UI copy is Japanese with an English gloss in parentheses (`"経費 (Expenses)"`); flash notices are Japanese only.
