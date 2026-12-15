# Freemon

A tax and bookkeeping app for Japanese freelancers (個人事業主), built around the yearly 確定申告: income and consumption tax calculations, double-entry bookkeeping (複式簿記), cashflow, and tax planning. It runs as a private instance on your own machine with no login, or hosted for several people who each sign in to their own books.

> これは税務シミュレーションツールです。参考用としてご利用ください。正式な申告には税理士にご相談ください。

## Features

- **確定申告**: income tax combining 給与所得 and 事業所得 (青色申告特別控除, 損益通算, 復興特別所得税), and consumption tax compared across 本則課税 / 簡易課税 / 2割特例.
- **Bookkeeping**: revenues (with any 源泉徴収税額 the client withheld) and expenses (家事按分, インボイス対応, online or in-person purchase, attached invoices and receipts) post journal entries automatically, and manual entries are supported. In-person expenses still missing a receipt photo are flagged. Reports: 仕訳帳, 総勘定元帳, 損益計算書, 貸借対照表.
- **Equipment and other assets** (設備・資産) are deducted the way the rules say, picked from the amount if you don't choose:
  - under ¥100,000: in full when bought;
  - under ¥400,000: in full via 少額減価償却資産の特例 (青色申告, ¥3,000,000 a year);
  - ¥100,000 to under ¥200,000: optionally 一括償却, a third a year for three years;
  - anything larger: 定額法 depreciation over its 耐用年数.
  
  Each year's share flows into 所得税 and the journal entries, and the 減価償却 page lays it out like the 青色申告決算書's 減価償却費の計算.
- **Recurring bills** (定期経費): set up rent, internet, phone and utilities once, with their category and 家事按分. The dashboard lists each month that's due and not recorded yet. Fixed amounts take one click (or one for all of them), varying ones just need the amount, and a month without a bill can be skipped. Nothing is recorded on its own. Any expense can be turned into one (定期経費にする).
- **Invoices and receipts** (請求書・領収書): enter your business details (事業者情報) and clients (取引先) once, then write a 請求書 or 領収書 with line items (quantity, an optional unit such as 時間, and unit price) at 10%, 8% (軽減) or 対象外, priced before or after tax, with optional 源泉徴収. On a wide screen the finished PDF sits beside the form and follows what you type. A client's 支払条件 (当月末, 翌月末, …) fills in the 支払期限 for you. For monthly billing, 複製 opens next month's copy of any document: the next number, dates a month later, and "11月分" in the subject and lines turned into "12月分", with the cursor on the first quantity so you type the hours and press Enter. Issuing one generates an A4 PDF on the server, keeps it as your issued copy and locks the content; with an インボイス登録番号 it carries everything a 適格請求書 needs (消費税 worked out once per rate, rounded down). An issued 請求書 becomes a sale with one click (売上として登録), with the PDF attached and its 源泉徴収税額 carried over, so 所得税 counts it as already paid, the books post it to 事業主貸 and the cashflow shows what the client actually pays; and a 領収書 can be made from it. Nothing reaches the books until you click.
- **Analysis and planning**: monthly cashflow, how much to set aside for 所得税・消費税・住民税・国保, and what 小規模企業共済 / iDeCo / 経営セーフティ共済 contributions would save.
- **Expense-first dashboard**: opens on this year, with 経費 front and centre (a quick-add row for everyday entries) beside 事業収入, and the once-a-year sections tucked below. Revenue that repeats is one 複製 away: it opens a filled-in row right under the entry (same client and amount, a month later), and Enter saves it. From January to March it links to last year's open 確定申告 and its deadlines.
- **Accounts and books** (帳簿): people sign in with an email address and a password, and everything they enter belongs to a book that only they can open, uploaded files included. Most people have one book; someone who keeps a second set of records adds another and switches between them from the sidebar. Each book has its own years, chart of accounts, clients, document numbers and business details.
- **Bulk import** of revenues and expenses from CSV ([below](#importing-revenues-and-expenses-from-csv)).
- **Receipt extraction** (experimental, off by default, no screen yet): a photo or PDF of a 領収書 is read into a date, vendor, 登録番号, total and per-rate amounts by a vision model, and plain rules then mark each field as fine, doubtful or missing so that only those need a look. For now it's a service and an accuracy test ([below](#receipt-extraction-experimental)).

## Requirements

- Ruby 4.0.10 (see `.ruby-version`) and SQLite 3
- Google Chrome, for the browser-based system tests
- libvips (`brew install vips`), used to prepare receipt photos (HEIC included) for extraction; the app runs without it, but the test suite needs it

## Getting started (development)

```bash
bin/setup   # installs gems, creates the database, starts the app
bin/dev     # afterwards: starts Rails and the Tailwind watcher
```

Then open http://localhost:3000 and sign in as `dev@example.com` with the password `password-for-development`. The development database (`storage/development.sqlite3`, ignored by git) is seeded with that user and a book of sample data: last year complete and this year up to last month. It's for working on the code and safe to reset (`bin/rails db:reset`); keep your real books in the personal instance below. No email is sent in development, so sign-up signs in directly and the forgotten-password page says to ask the administrator (see [Email](#email)); http://localhost:3000/rails/mailers shows the mails, with links that work, for the first user.

## Using it for your own books

Your real data runs as a separate, private instance: production mode, data kept outside the repo in `~/Library/Application Support/Freemon`, served over HTTPS at https://freemon.localhost:4443.

```bash
brew install mkcert && mkcert -install   # once: lets this Mac trust the local certificate (asks for your password)
bin/freemon setup                        # once: data folder, secret key, certificate, database
bin/freemon                              # start, then open https://freemon.localhost:4443
```

- **No login screen:** the instance has one user, you, and the app signs you in by itself, only for requests from this Mac.
- **Other commands** go through `bin/freemon` too, so they reach your data instead of the development database: `bin/freemon expenses:import FILE=expenses.csv`, `bin/freemon console`.
- **Backups:** `bin/freemon backup [DIR]` snapshots the database and receipts, safely even while the app runs. `bin/freemon restore DIR` puts one back, after first backing up the current state. Keep copies off this Mac (an external disk, say), but don't put the live data folder itself in iCloud or Dropbox, where syncing can corrupt SQLite.
- **Updates:** after a `git pull`, the next `bin/freemon` installs any new gems and applies any migrations. When there are migrations to run, it first snapshots your data into `backups/<time>-before-update` in the data folder, and it doesn't start if the snapshot or a migration fails (a failed migration is rolled back, so nothing is half-changed; the message says how to go back). `bin/freemon update` does the same without starting, and `FREEMON_HOME=/path/to/a/copy bin/freemon update` tries an update on a copy first.
- **Safety:** Rails refuses destructive database tasks (`db:reset`, `db:drop`, …) against this instance. It has no login screen, so it only listens on 127.0.0.1 and only answers to `freemon.localhost`; don't expose it to a network. To let other people in, host it as below instead.

## Hosting it for other people

Started in production without `bin/freemon` (and without `DEMO_MODE`), Freemon is a hosted instance: everyone signs in, and each person sees only their own books.

| Variable | What it does |
|---|---|
| `OPEN_SIGNUP=1` | Lets anyone create an account at `/sign_up`. Without it sign-up is closed and the page doesn't exist. |
| `SMTP_ADDRESS` and the rest | Outgoing mail: see [Email](#email) below. Optional. |

- **Adding users with sign-up closed:** `bin/rails users:create EMAIL=taro@example.com` asks for a password and makes the user with their first book. Users made this way never have to confirm their address.
- **TLS:** the app expects a proxy in front that terminates TLS (Kamal's does), and only sends its session cookie over HTTPS.
- **Limits:** sign-in and password reset allow 10 attempts in 3 minutes per IP address, sign-up 5 an hour, and sending the confirmation mail again 5 an hour.
- **Files** people upload are served only to the signed-in owner of the book they belong to. There are no shareable file links.

### Email

Email is optional. A hosted instance sends mail when `SMTP_ADDRESS` is set, through any SMTP server (your provider's, or a service such as Resend, Postmark or Amazon SES over SMTP). Nothing else switches it on or off.

| Variable | What it is |
|---|---|
| `SMTP_ADDRESS` | The SMTP server. Setting it turns mail on. |
| `SMTP_PORT` | Default `465`, which is TLS from the start. Any other port (usually `587`) must upgrade with STARTTLS; if the server can't, sending fails rather than going out unencrypted. |
| `SMTP_USERNAME`, `SMTP_PASSWORD` | The server's sign-in, if it needs one. |
| `MAILER_FROM` | The From address, for example `Freemon <books@example.com>`. Required with mail on. |
| `APP_HOST` | The public hostname, used in the links of the mail. Required with mail on. |

With `SMTP_ADDRESS` set and `APP_HOST` or `MAILER_FROM` missing the app refuses to start, rather than send links to nowhere.

| | With mail | Without mail |
|---|---|---|
| Sign-up | Shows "check your inbox" and sends a link (valid 24 hours). The link opens a page with one button; pressing it confirms the address, makes the person's first book, signs in and lands on the dashboard. (Opening the link alone changes nothing, so mail scanners that follow links can't confirm anyone.) The answer is the same for an address that is already registered, which gets a note in its inbox instead. | Signs in directly. No address is ever checked. |
| Signing in before confirming | The right password gets the "check your inbox" page and a new link, not the app. | Not applicable: everyone signs in. |
| Forgotten password | A reset link by mail (valid 15 minutes). | The page says to ask the administrator, who runs `bin/rails users:reset_password EMAIL=taro@example.com`. It prints a new random password once and signs that user out everywhere. |

- **Open sign-up without mail lets anyone register with someone else's address.** Nothing checks that a person owns the address they type, and whoever takes an address first holds it. The app logs a warning at boot in that case. It is fine for an instance where you know everyone (or keep sign-up closed and use `users:create`); for strangers, set up mail.
- **Turning mail on later:** people who signed up while it was off are asked to confirm their address the next time they sign in. Everyone who was there before this feature, and everyone made with `users:create`, already counts as confirmed.
- The personal instance (`bin/freemon`) and the demo never send mail, whatever is set.
- In development nothing is sent; http://localhost:3000/rails/mailers shows each mail.

## Receipt extraction (experimental)

This is the only part of Freemon that sends anything off your machine, so it is off unless you turn it on: it runs only when `FREEMON_ANTHROPIC_API_KEY` holds an [Anthropic API key](https://platform.claude.com/), and never in the demo. With the key set, each receipt you scan is sent to Anthropic's API to be read; without it nothing is sent anywhere. Keep the key in your shell, not in the repo. `bin/freemon` says so at start-up when it's on.

There's no screen for it yet. What exists is the pipeline (prepare the file, one model call with a strict output format, then rule-based checks per field) and a command that measures it on your own receipts:

```bash
export FREEMON_ANTHROPIC_API_KEY=sk-ant-...
bin/rails receipts:eval                           # every file in eval/receipts against ground_truth.csv
bin/rails receipts:eval MODEL=claude-haiku-5-5    # the same with another model
bin/rails receipts:compare A=eval/runs/<one>.json B=eval/runs/<other>.json
```

[`eval/receipts/README.md`](eval/receipts/README.md) explains the folder and the hand-written `ground_truth.csv`. The report gives accuracy per field, every miss, time and tokens, and the number that matters most: of the fields the model got wrong, how many the checks flagged. The receipts and the saved runs are ignored by git.

`RECEIPT_EXTRACTION_MODEL` (default `claude-opus-5-5`) and `RECEIPT_EXTRACTION_EFFORT` (default `medium`) choose the model outside the eval.

## Importing revenues and expenses from CSV

Both imports read a hand-made CSV with a header row. They show a dry run first and only save with `COMMIT=1`:

```bash
bin/rails revenues:import FILE=sales.csv            # dry run: lists what would be saved
bin/rails revenues:import FILE=sales.csv COMMIT=1   # saves
bin/rails expenses:import FILE=expenses.csv         # the same for expenses
```

For your real books, run them through `bin/freemon` instead of `bin/rails`. The rows go into the database's book when it has only one, as a personal instance does. With several books, the command lists them and asks for `BOOK=<id>`.

Revenues need 日付, 取引先 and 金額; 源泉徴収 (the tax the client withheld) is optional:

```csv
日付,取引先,金額,源泉徴収
2026-07-31,株式会社テックコープ,"¥550,000",51050
2026/8/31,合同会社デザインラボ,220000
```

Expenses need 日付, 内容 and 金額; カテゴリ, 按分率, インボイス, 購入方法, 区分, 償却方法 and 耐用年数 are optional:

```csv
日付,内容,金額,カテゴリ,按分率,インボイス,購入方法
2026-07-01,MacBook Pro,298000,備品,80%,y,オンライン
2026-08-15,技術書,3520,書籍,,,店頭
```

- Amounts are tax-included yen (税込); `¥`, `円`, commas and full-width digits are all accepted.
- Dates can be written `2026-07-31`, `2026/7/31` or `2026年7月31日`. Each row is filed under the book's fiscal year of its date, which must already exist.
- カテゴリ takes any part of a category's name (`備品`, `器具`, `家賃`, `Equipment`, …), plus `光熱費`, `地代家賃` and `交際費`. Blank カテゴリ and 按分率 cells mean その他 and 100%.
- インボイス is `y` (あり) or `n` (なし); `○` / `×` and `yes` / `no` work too. If you don't track invoices, leave it blank, write `null`, or leave the column out. That leaves the status 未設定, which is also where new expenses in the form start. Only 本則課税 uses it, and it never credits an unset expense; under 簡易課税 and 2割特例 it doesn't matter.
- 購入方法 is `オンライン` or `店頭`; blank means 店頭・対面. Online purchases get an e-receipt by email, so only in-person ones are flagged (要領収書) in the expense list until a receipt photo is attached.
- 区分 is `経費` (the default) or `資産`. For an asset, 償却方法 is `全額経費`, `特例`, `一括` or `定額`; leave it blank to pick one from the amount. 定額 needs 耐用年数 in years, e.g. `4` for a PC.
- Files can be UTF-8 or Excel's Shift_JIS.
- Nothing is saved if any row has an error, and rows identical to an existing record are skipped, so re-running a file is safe.

## Development

```bash
bin/rails test          # unit and integration tests
bin/rails test:system   # system tests
bin/rubocop             # lint
bin/ci                  # everything CI checks: lint, security audits, tests, seeds
```

GitHub Actions runs the same checks on every branch push. Architecture notes for working on the code are in [CLAUDE.md](CLAUDE.md).

## Known limitations

- Tax rules are fixed constants applied to every year. They predate the 2025 (令和7年) reform that raised 基礎控除 and the 給与所得控除 minimum, so for most incomes the app overstates income tax for 2025 onward.
- 2割特例 is always offered, but it only applies to eligible businesses for tax years up to 2026.
- 住民税 and 国保 are estimates. 国保 uses 東京23区 rates from around 2024 and doesn't model 軽減.
- The 少額減価償却資産の特例 limit is ¥400,000, following the 2026 rules; it was ¥300,000 before, and like the other rules it applies to every year.
- 定期経費 are dated on their payment day, so a bill paid in January for December's usage counts in the new year. That's a common simplification if you stick to it every year; strictly accrual-based books would put it in December as 未払金.
- Only 個人事業主 books exist. A book records which kind of taxpayer it is for, so that 法人 can be added, but nothing corporate is implemented.
- A book can't be shared with an accountant or anyone else, and there's no deleting a book or an account from the app.
- Without [email](#email), sign-up doesn't confirm addresses. It never says an address is already registered, but since signing up signs you straight in, a refusal with nothing else wrong still gives that away; the hourly limit is what bounds it. With email the answer is the same either way. Signed-in browsers stay signed in until they sign out or the password is reset.
- The book you're looking at is remembered per browser, not per tab. A form left open in one tab while another tab switches books is refused rather than saved into the wrong book (this check needs JavaScript).
- The balance sheet carries balances from year to year, but there are no opening balances or 売掛金 collections yet. 普通預金 can therefore go negative and 売掛金 only grows; record those with manual journal entries.

## Deployment

The app is set up for Kamal 2 on a single server with SQLite; the databases and uploads live in the `freemon_storage` volume. `config/deploy.yml` still has placeholder server and registry values, so it hasn't been deployed yet. As written it deploys the public demo (`DEMO_MODE: true`): sample data that every visitor shares, with no accounts, wiped and rebuilt every night. Remove `DEMO_MODE` to deploy a hosted instance (see [above](#hosting-it-for-other-people)), and give it an SMTP server if it should confirm addresses and reset passwords by [email](#email).

## License

Copyright (C) 2026 Joseph

Freemon is free software, released under the [GNU Affero General Public License v3.0](LICENSE). You can use, change and share it under those terms; if you run a modified version as a network service, you must offer its users the source code.
