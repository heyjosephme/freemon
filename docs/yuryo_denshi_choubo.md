# 優良な電子帳簿: requirements, gaps and a design for the history

Researched 2026-12-30 from official pages only. This is research and design: no code was changed, and nothing here is a statement that Freemon complies with anything. **Nothing in the UI, the README or the locale files may say so either** until the work below is done and the open questions in §8 are answered.

The goal: a sole proprietor who keeps their books in Freemon can meet the 優良な電子帳簿 requirements, which from 令和9年分 (2027) is one of two ways to the 75万円 青色申告特別控除 (with 正規の簿記 and e-Tax). The other way, デジタルシームレス保存 (a 特定電子計算機処理システム for 電子取引), is not examined here.

## Decisions (owner, 2026-12-30)

- **Design A** (§5): edit in place, keep every version.
- **First year claimed: 2028.** No rush for 2027-01-01. Groups 1 and 2 of §6 are to be finished and deployed before 2028-01-01.
- **75万円 only.** The history table stays open to other record types, but step 9 (the 加算税 reduction's 補助簿) is not built.
- **Audience:** the owner's own return, self-hosters and hosted users. JIIMA certification is not a goal now, and nothing should close the way to it: the method is the one 通達 8-9⑴ names, and JIIMA judges from the manual (S1 問56), so the 操作説明書 of step 8 is written to that standard.
- **Deleting a year** is refused while it has expenses, sales or manual entries. A year that holds only automatic entries can be deleted, and their history is kept (step 2b).
- **`user_id`** is recorded on every version.
- **Entry cycle:** monthly, finished by the end of the following month. That is the 事務手続 template's default; each user can change theirs, within the two months of B3.
- The unclear points go to the 税務署 or a 税理士 before step 11 and before any wording reaches users (§8, in Japanese).
- **No way down.** The history's migration is irreversible: a mistake is undone by restoring the snapshot taken before the update, or fixed by a reviewed forward migration. 2027 is the rehearsal year.
- **Steps 2, 2b and 3 are released together**, so no real book runs with part of the history.

## 1. Sources

| id | document | where |
|---|---|---|
| S1 | 電子帳簿保存法一問一答【電子計算機を使用して作成する帳簿書類関係】令和8年7月, 国税庁 (問1–60, read in full) | [PDF](https://www.nta.go.jp/law/joho-zeikaishaku/sonota/jirei/pdf/0026007-006_01.pdf) |
| S2 | 青色申告特別控除75万円の要件判定チェックシート (優良な電子帳簿) and its 別紙 | [PDF](https://www.nta.go.jp/law/joho-zeikaishaku/sonota/jirei/pdf/0026011-062_01.pdf) |
| S3 | お問合せの多いご質問（令和8年11月）, the additions to S1 (追1–追5, 補1–2) | [PDF](https://www.nta.go.jp/law/joho-zeikaishaku/sonota/jirei/pdf/otoiawase_0811.pdf) |
| S4 | 電子帳簿保存法施行規則 第2条第2項 and 第5条, as in force on 2027-01-01 (e-Gov revision `410M50000040043_20270101_507M60000040028`) | [e-Gov](https://laws.e-gov.go.jp/law/410M50000040043) |
| S5 | 租税特別措置法施行規則 第9条の6, as in force on 2027-01-01 (revision `332M50000040015_20270101_508M60000040021`) | [e-Gov](https://laws.e-gov.go.jp/law/332M50000040015) |
| S6 | 所得税法施行規則 第58条, 第59条, 第63条 | [e-Gov](https://laws.e-gov.go.jp/law/340M50000040011) |
| S7 | 電子帳簿保存法取扱通達 (4-4, 4-5, 4-6, 4-7, 4-14, 8-5, 8-7 to 8-16) | [PDF](https://www.nta.go.jp/law/tsutatsu/kobetsu/sonota/030628/pdf/01.pdf) |
| S8 | A1-15・H4-9, the 届出 procedure page | [page](https://www.nta.go.jp/taxes/tetsuzuki/shinsei/annai/shinkoku/annai/09_2.htm) |
| S9 | 青色申告特別控除の適用判定フローチャート（令和9年分の確定申告から）, 令和8年11月 | [PDF](https://www.nta.go.jp/taxes/shiraberu/shinkoku/kojin_jigyo/0026011-122.pdf) |

Notes on reading them:

- **Paragraph numbers moved.** The 優良な電子帳簿 requirements are 規則第5条**第4項** from 2027-01-01 and 第5条**第5項** until 2026-12-31 (S1 says so at every mention). This document uses the 2027 numbering. The 通達 text read (S7) and the 届出 page (S8) still say 第5項; the item numbers S1 cites (8-9, 8-10, 8-12 …) match S7's content, but whether S7 is the latest consolidated edition was not confirmed.
- **Not read:** 租税特別措置法 第25条の2 itself (only its 施行規則 and the NTA's material), the 財務大臣告示 that lists each book's 記載事項, the 届出書's 記載要領, JIIMA's certification criteria, and the デジタルシームレス保存 checklist.
- "Unclear" below means the sources read do not settle the point. Nothing is filled in from memory.

## 2. What the 75万円 deduction needs, and which part is the software's

S2's main sheet has five basic items and one line that says every item of the 別紙 is 適:

1. 青色申告の承認, 2. 事業所得 or 事業的規模の不動産所得, 3. 正規の簿記, 4. no 現金主義の特例, 5. 確定申告書・貸借対照表・損益計算書 sent by e-Tax by the deadline (the user's; Freemon has `blue_return`, `bookkeeping: double_entry`, `submission: e_tax` as the year's settings and files nothing itself).

The 別紙 is where the books come in. Its header says a JIIMA-certified product lets the user skip several items (確認不要); **Freemon is not certified, so a Freemon user must be able to tick every item themselves**, in the "JIIMA認証ソフト以外" column. §3 follows the 別紙 item by item.

## 3. Requirements, one by one

Kind: **code** (Freemon must change), **docs** (a document Freemon should supply), **user** (only the taxpayer can do it).

### 3.1 Which books

| # | requirement | source | Freemon today | gap | kind |
|---|---|---|---|---|---|
| A1 | For the **75万円 deduction**, only **仕訳帳 and 総勘定元帳** must be 優良な電子帳簿 | S5 措規9の6②③; S3 追3; S2 別紙 基本2 | Both are views over `journal_entries` / `journal_entry_lines`: `Views::FiscalYears::Journal`, `Views::FiscalYears::GeneralLedger` (`fiscal_years#journal`, `#general_ledger`), plus 仕訳帳.csv in `YearExport` | The gaps of 3.2–3.5 apply to these two | code |
| A2 | For the **過少申告加算税 reduction** (5%), every 特例国税関係帳簿 the taxpayer keeps must qualify as well: 仕訳帳, 総勘定元帳 and the "その他必要な帳簿" they make. S3 lists 売上帳, 仕入帳, 経費帳, 売掛帳, 買掛帳, 受取手形記入帳, 支払手形記入帳, 貸付帳, 借入帳, 未決済項目に係る帳簿, 固定資産台帳, 繰延資産台帳, 賃金台帳. Not 現金出納帳 (S1 問52) or 商品有高帳 (問42). All of them, not some (問39 解説) | S4 規5①; S1 問39, 問40, 問42; S3 追3; S7 8-2 | The expense list (`Views::Expenses::Index`, `ExpenseFilter`), the sales list, 減価償却費の計算 (`fiscal_years#depreciation`) and the unreceived-sales list hold what a 経費帳, 売上帳, 固定資産台帳 and 売掛帳 hold | **Unclear whether those screens are "帳簿" in this sense** or only the input from which the 仕訳帳 is made. If they are, each needs history, cross-references and search too (step 8). S1 問19 says the individual transaction data behind a 仕訳帳 must be kept with it, which Freemon does: an entry is made per transaction, not per total | code, if wanted |
| A3 | What a 仕訳帳 records: in order of occurrence, 取引の年月日, 内容, 勘定科目, 金額. A 総勘定元帳: per account, 記載の年月日, **相手方の勘定科目**, 金額. These are the 記録事項 whose history must be kept (S1 問27 注) | S6 所規59①② | 仕訳帳 shows date, 摘要, accounts, amounts. 総勘定元帳 shows date, 摘要, debit, credit, balance | **総勘定元帳 has no 相手方勘定科目 column** (`general_ledger.rb:40-48`). This is a gap in the ledger itself, whatever the deduction | code |

Two more gaps in the books themselves, found while building step 4 and closed by it:

| # | requirement | source | Freemon before step 4 | gap | kind |
|---|---|---|---|---|---|
| A4 | One 仕訳帳: a taxpayer shows the book they keep | — (not a rule of the sources: two pages listing the same entries differently is a risk of showing the wrong one) | Two pages: `journal_entries#index`, in the sidebar, and `fiscal_years#journal`, which nothing linked to | One is kept (the sidebar's); the other's address redirects to it | code |
| A5 | The 総勘定元帳 closes each account where the 貸借対照表 does: the two are made from the same entries (正規の簿記, S2 用語 "損益計算書と貸借対照表が導き出せる") | S6 所規58①, S2 | Every account's page started the year at 0, so from a book's second year its closing balance was the year's movement only | A 前期繰越 row from the same calculation the 貸借対照表 uses (`BalanceSheetReport`), also for an account with no entry in the year | code |

### 3.2 History of corrections, deletions and late entries (別紙 3)

| # | requirement | source | Freemon today | gap | kind |
|---|---|---|---|---|---|
| B1 | When a 記録事項 is corrected or deleted, the fact and the content can be confirmed, from the first input on. Accepted: (A) a system that allows direct correction and **automatically records** the content before the change and the change, in the same or another 電磁的記録; (B) a system that allows no direct correction, where corrections are 反対仕訳 carrying information that identifies the original | S4 規5④一イ⑴; S7 8-8, 8-9; S1 問26; S2 別紙 3⑴① | None. `JournalEntrySync.sync` deletes the source's entries and creates new ones on every save (`journal_entry_sync.rb:66-67`); `OpeningBalances#save` does the same; a manual entry is updated in place (`journal_entries_controller.rb#update`); `fiscal_years#destroy` deletes a year's entries. Nothing keeps the earlier content | The whole requirement. See §4 and §5 | code |
| B2 | An exception: corrections within a period set in the 事務手続 document, at most **one week** from input, need no history | S7 8-10; S1 問27; S2 別紙 3⑴② | — | Not needed if every change is recorded (recommended: one rule, no clock) | — |
| B3 | An entry made **after the normal processing period** can be seen to be one. Accepted: each record automatically gets its 入力日 or a 一連番号, which can't be corrected or deleted. The normal period is the business's own cycle (daily, weekly, monthly), **two months at most** | S4 規5④一イ⑵; S7 8-11; S1 問28, 問29, 問30; S2 別紙 3⑵ | `journal_entries.created_at` exists but is reset every time the source record is saved, because the entry is recreated. No number. Neither is shown | A 入力日 and a 伝票番号 per entry, set once by the system, never changed, shown in the books and the export | code |
| B4 | Books are kept as the year goes. Entering a whole year after it ends is not accepted, on paper or electronically | S1 問20, 問29, 問42 注; S3 追2 | Freemon is built for weekly or monthly batches, which fits. Nothing stops a year typed in the following March | The user's conduct. The 事務手続 document should state their cycle (monthly at most two months) | user, docs |

### 3.3 Tracing between books (別紙 4)

| # | requirement | source | Freemon today | gap | kind |
|---|---|---|---|---|---|
| C1 | Records in one book and the related records in another can be confirmed **from each side**. Where each record is posted individually (S1 問31 図1: both books output from the same 明細データ), a 一連番号 or 伝票番号 on both that shows they are the same transaction. Where totals are posted, what was totalled | S4 規5④一ロ; S7 8-12; S1 問31 図1–3; S2 別紙 4 | 仕訳帳 and 総勘定元帳 are two views of the same lines (図1's case), so the link exists in the data. Neither screen shows any number; 仕訳帳.csv has `仕訳ID` = `journal_entries.id`, which changes whenever the source is saved | A stable 伝票番号 shown on every row of both books and in the export. Two entries of the same date and amount can't be told apart today, which is exactly 図1's example | code |
| C2 | With more than one system, the same link across them | S1 問41 | One system | — | — |
| C3 | (Only if A2 is wanted) the same between the 補助簿 and the 仕訳帳 | as C1 | `journal_entries.source_type/source_id` links an entry to its expense or sale; not shown either way | The 伝票番号 on the expense and sales rows, and the source on the entry | code, if wanted |

### 3.4 Search, display and printing (別紙 2)

| # | requirement | source | Freemon today | gap | kind |
|---|---|---|---|---|---|
| D1 | Search by 取引年月日, 取引金額 and 取引先. Per book (S7 8-14): **仕訳帳: 取引年月日 and 取引金額; 総勘定元帳: 記載年月日 and 取引金額**; 補助記入帳 and 補助元帳 add 取引先名称; 固定資産台帳 is 資産名. A search by the 一連番号 also counts (8-14 注). Only the records found are shown, on screen **and on paper** | S4 規5④一ハ⑴; S7 8-13, 8-14; S2 別紙 2⑵ | 仕訳帳: no search at all. 総勘定元帳: choose an account, nothing else. (The expense list has all of it: `ExpenseFilter`) | Date and amount search on both books. **Unclear:** S2 2⑵ says "各帳簿…取引年月日、取引金額及び取引先名称", while 8-14 asks no 取引先 of the 仕訳帳. Making the 摘要 searchable covers both readings cheaply | code |
| D2 | Records with **no value** in a search field can be searched for | S7 8-13; S2 別紙 2⑴ | A journal entry always has a date and amounts. `ExpenseFilter` finds "no 支払元" but not "no 支払先" | Nothing for the two books; a "no 支払先" filter if A2 is wanted | code, if wanted |
| D3 | Date and amount by **range**, and **two or more fields combined** (AND is enough; narrowing step by step counts). **Both are waived when the taxpayer can hand the data over on request** (ダウンロードの求め). Waived only if they comply with every such request, in the form asked: a refusal of any part loses the waiver | S4 規5④一 (the bracket) and ハ⑵⑶; S1 問15, 問32, 問21, 問22; S7 4-14, 8-15, 8-16; S2 別紙 2⑶ | 仕訳帳.csv in the year's ZIP (`YearExport`), CSV as S1 問21 asks. PDF alone would not do (問22) | The export must carry what the books carry: 伝票番号, 入力日, and the history. A 総勘定元帳.csv is not demanded anywhere but is one more sheet from the same lines. Ranges and combinations are cheap enough to build anyway (`ExpenseFilter` is the model), so the user doesn't depend on the waiver | code |
| D4 | A computer, program, display and printer **with their manuals** where the books are kept, able to show and print the records 整然とした形式及び明瞭な状態で、速やかに. A screen print is fine if one record isn't split across sheets; a nearby pay printer is accepted (S3 補1); a cloud server counts as "at the place" (S1 問13) | S4 規2②二; S1 問10, 問11, 問13, 問16; S7 4-7, 4-8; S2 別紙 2⑷ | Both books are plain tables on screen. There is **no print stylesheet anywhere** (no `print:` class, no `@media print`): a browser print includes the sidebar. The 総勘定元帳 shows one account at a time, so printing it all is one print per account | Print styles for the two books, and the whole 総勘定元帳 in one go | code |

### 3.5 Documents (別紙 1)

| # | requirement | source | Freemon today | gap | kind |
|---|---|---|---|---|---|
| E1 | システムの概要書 and the development documents (system overview, data flow, specifications, file definitions, program list). **Not required when the program is not one the taxpayer developed** | S4 規2②一イ・ロ and its bracket; S7 4-5, 4-6⑴⑵; S2 別紙 1⑴ ("市販のプログラムを使用する場合を除く") | The source is public (AGPL), with `CLAUDE.md` and `db/schema.rb`. No document written as a システム概要書 | For **you**, the developer and a user, this applies. For another self-hoster the rule's test is who developed the program; S2 paraphrases it as 市販, and **whether free software one installs oneself is "市販" is unclear**. One overview document in the repo serves both | docs |
| E2 | 操作説明書 for the system, from the first input screen on. An online manual counts if it can be shown and printed promptly | S4 規2②一ハ, 二; S1 問8; S7 4-6⑶; S2 別紙 1⑵ | None. The README describes features, not operation | A manual for entering, correcting, searching, viewing history, printing and exporting, reachable offline for a self-hosted instance | docs |
| E3 | A document of the **事務手続**: who enters, by when, how corrections and deletions are made, who keeps the data and how. NTA publishes a sample (S1 問9) | S4 規2②一ニ; S7 4-6⑷; S1 問9; S2 別紙 1⑷ | None | The user writes and keeps it. Freemon can ship a template that matches how Freemon works | docs, user |
| E4 | The contract, if processing is entrusted to someone | S2 別紙 1⑶; S1 問20 | — | Only for a user who has a 記帳代行. Whether an account on someone else's hosted Freemon is "委託" is not addressed; S1 問13 treats cloud use as a question of where the records can be shown, not as 委託 | user |

### 3.6 Retention, the 届出書 and the start date

| # | requirement | source | Freemon today | gap | kind |
|---|---|---|---|---|---|
| F1 | 帳簿 are kept **7 years**, counted from the day after March 15th of the year after the book is closed. Backups are not required but "望まれる" | S1 問3, 問17; S6 所規63 | Nothing expires. `bin/freemon backup` snapshots the personal instance. A year can be deleted with everything in it (`fiscal_years#destroy`) | The user must keep the data and a way to read it for the period, across upgrades. Deleting a year with entries is refused while the year has expenses, sales or manual entries (step 2b) | user, code |
| F2 | After a change of system, the old records must still meet the requirements, or be kept in a way that does | S7 4-36; S1 問14, 問37 | — | Someone who leaves Freemon keeps a working copy or the export. Docs | user, docs |
| F3 | A **届出書** (国税関係帳簿の電磁的記録等による保存等に係る…特例の適用を受ける旨の届出書) to the 所轄税務署長, naming the books, the start date and the software, **by the filing deadline of the year claimed** (March 15th of the following year). Its title changes from 65万 to 75万 around March 2027. Not needed again by someone already taking 65万 through 優良な電子帳簿. A change of software needs a 変更届出; a new version of the same software does not | S4 規5①③; S5 措規9の6⑤; S7 8-5; S1 問43, 問51; S2 別紙 基本1; S8; S9 留意事項5 | — | The user's. The docs should say what to write for the software | user, docs |
| F4 | **From the first day of the year.** The year's books must be kept under the requirements "最初の記録段階から一貫して". S3 追5: software that meets the requirements **introduced partway through a year does not qualify that year** | S5 措規9の6③; S3 追5; S7 4-4, 8-7; S1 問6 解説, 問59; S2 別紙 基本2 | — | See 3.7 | code, user |
| F5 | The records are made electronically from the first stage (明細データ), not copied from paper books or a notebook kept on the side after the year | S2 別紙 基本3; S1 問4, 問42 注 | Entries are typed or imported as CSV per transaction | A spreadsheet kept all year and imported once afterwards would not be this. User's conduct | user |

### 3.7 What "from January 1st" means

- The requirement is per year (措規9の6③: "その年における…帳簿書類"). Earlier years in the same database don't have to qualify, and a year that doesn't qualify does no harm to the next.
- **A year in which Freemon started meeting the requirements after January 1st does not qualify.** The history (group 1 of §6) cannot be added afterwards, so it is the part that certainly has to run from the first day.
- **Unclear: whether the history alone is enough on the first day.** 措規9の6③ asks that the year's books be kept "第五条第四項に規定する要件を満たす" from the first record, and that paragraph holds the search function, and through 規2② the display, the printing and the documents, as well as the history. Nothing read says that a search screen or a manual added in June, over records whose history was complete from January 1st, is or isn't "中途に導入". So the plan does not rely on it: **everything in groups 1 and 2 is to be deployed before January 1st of the first year claimed** (2028).
- **Someone who moves to Freemon in the middle of a year** gets nothing for that year from this route, and can qualify from the next January 1st. Their 届出書 can still wait until the return is due.
- **Someone who starts a business in the middle of a year**: for the 加算税 reduction, the start date takes the place of January 1st (S1 問44, 問59; S7 4-4 "原則として"). S3 追5 does not mention this case for the 75万円 deduction. **Unclear**, though 4-4 is the same rule for both.
- **Unclear: a year with no entry yet.** If the upgrade lands on January 10th and nothing dated in the new year had been entered, were the books "備え付け" under the requirements from the first day? 追5 speaks of introducing software "課税期間の中途に" and gives the example of paper books kept until then; it says nothing about an empty book. With 2028 as the first year this no longer decides anything, but the answer is worth having for users who install later.
- Freemon makes entries by itself when a year is created (earlier assets' depreciation, collections received that year, last year's 消費税 payment). Those would be the year's first records, so the year should be created after the upgrade, not before.

## 4. Where today's design conflicts

### 4.1 `JournalEntrySync` deletes and recreates

`sync` begins with `JournalEntry.where(source: source).destroy_all` and posts again. Every save of an expense or a sale therefore gives its entries new ids and new `created_at`, and the old lines are gone. It also runs `sync(fiscal_year)`, so **the year's 消費税 entries are deleted and recreated on every save of any expense or sale**, changed or not. Against the requirements:

- B1: a correction leaves no trace of what was there.
- B3: the input date is overwritten by the date of the latest edit.
- C1: there is no identity to hang a 伝票番号 on.

The fix is the same in either design of §5: sync must **compare** what should exist with what does, entry by entry, and touch only what differs. That needs a stable name for each entry a source produces (its role):

| source | roles |
|---|---|
| `Revenue` | `sale`, `collection` |
| `Expense` | `payment` (the expense, or an asset's purchase), `depreciation:YYYY` per year |
| `FiscalYear` | `consumption_tax_accrual`, `consumption_tax_payment` |
| `Book` | `opening` |

An unchanged entry is then left alone, with its number and input date; a changed one is a correction; one that should no longer exist is a deletion.

### 4.2 Settings that rewrite entries

- Saving a year (`FiscalYear#sync_consumption_tax_entries`) reposts its and the previous year's 消費税 entries: a change of method, of 簡易課税's class or of 計上時期 changes or removes them.
- Creating a year posts earlier assets' depreciation, the year's collections and last year's 消費税 payment, and may take the 開始仕訳 from the year after. Deleting a year deletes all its entries and hands the 開始仕訳 on.
- **An update of Freemon can change what the next save computes** (a corrected rate in `TaxRules`, a changed posting rule) without the user changing anything.

None of this is forbidden: S7 8-9⑴ accepts direct correction as long as the earlier content is recorded automatically. But each of these is a correction of a recorded entry and must leave one, with its cause (which record or setting was saved, and which version of Freemon), or the history reads as unexplained changes. The year-end entries (消費税, 減価償却) will collect a correction for every sale and expense that moves them; that is accurate, and the history screen can fold them.

### 4.3 Everything can be edited or deleted

| what | effect on the two books | needed |
|---|---|---|
| expense, sale | their entries change or disappear | history of the entries (B1). Fields that never reach the journal (支払先, インボイス, receipts) matter only under A2 |
| manual journal entry | updated in place, lines replaced | the same history |
| 期首残高 | the 開始仕訳 is deleted and recreated | the same, through the same comparison |
| **account** (`accounts#update`: code, name, type) | **every entry that uses it now shows another 勘定科目**, in every year; a change of type moves it between 損益計算書 and 貸借対照表. No entry row changes | the history must keep each entry's account **code and name as they were**, and record the account's own changes (S1 問18: master data that the records show must be kept for the period it applied) |
| 定期経費 | none: a template. What it records is an ordinary expense | nothing |
| fiscal year | 4.2 | history that survives the year's deletion |

Easy editing stays. What changes is that each of these leaves a record behind it.

### 4.4 Direct access to the database

What the sources ask **of the software**: that corrections and deletions made through it are recorded automatically (8-9⑴), and that the 入力日 or 一連番号 it attaches can't be corrected or deleted (8-11; S2 別紙 3⑵ "付加した情報を訂正し又は削除することができない"). What they ask **of the user**: the 事務手続 document (who enters, how corrections are made, who keeps the data), and, as advice, a person responsible for the data, a 管理規則 and backups (S1 問12, 問17). S1 問55 注 adds that even certified software only qualifies while it is set up and used as its manual says.

**The sources read say nothing about an owner or operator who can open the database underneath the application.** They describe "システム" and what it lets its user do; whether a SQLite file the taxpayer can edit with another tool affects the judgement is not addressed, and this document does not guess. (Desktop accounting software that keeps its data in a local file would raise the same question. That is an observation, not a source.) So:

- **Software:** no screen, task or import may change an entry without the history (a source-reading test like `ScopingLintTest` can hold that); the history table refuses `UPDATE` and `DELETE` through database triggers, so neither the app nor a casual console session can rewrite it (how they are kept in place is below). A trigger can be dropped by someone determined; it marks the line, it doesn't make crossing it impossible. An optional hash chain over the history (step 10) would make a rewrite detectable. No source asks for one.
- **User:** their 事務手続 document says that the books are entered and corrected only through Freemon and that the database is never edited directly. `bin/freemon COMMAND` (a Rails console on real data) is the obvious way to break that and the manual should say so.
- **Hosted instances:** the operator can reach every book's database. Nothing read addresses it; S1 問13 only asks that the records can be shown and printed at the taxpayer's place.

**Keeping the triggers in place.** `db/schema.rb` cannot carry them: Rails' Ruby schema dump has no triggers, so a database made by `db:schema:load` or `db:prepare` (every new install, the Docker entrypoint, every test database) would have the table and no guard, and a migration alone would only ever cover databases that already existed. Switching to `structure.sql` would carry them but needs the `sqlite3` command wherever a schema is loaded, for one table's sake. Instead the triggers are owned by code, not by the schema file:

- `Freemon::LedgerGuard.install` runs `CREATE TRIGGER IF NOT EXISTS` for the four triggers (no update; no delete; no insert that names an existing id, which is how `INSERT OR REPLACE` would overwrite a row without firing the delete trigger; versions of a record in order). It is idempotent and keeps no memory of having run.
- It is called from three places: the migration that creates the table (before it writes the baseline rows); at boot, when the table exists (not in the test environment); and **by `LedgerHistory.record` itself, inside the transaction of every write**. The last is the invariant: the only code that inserts a history row installs the guard first, so no database, however it was made, can hold a row without the triggers.
- **Tests, on freshly loaded databases:** the ordinary test databases are made by schema load, so one test there records a version and expects `UPDATE` and `DELETE` on it to raise; a second, in a production subprocess, runs `db:prepare` into a scratch folder, boots, and expects the triggers in `sqlite_master` before anything was written, then tries every rewrite and the demo's reset against it. A third reads the source and fails on `DROP TRIGGER` anywhere in `app/`, `lib/` or `db/`.

**The demo's nightly reset** (`Freemon::Demo.reset!`) deletes every table's rows, which the triggers would refuse. The reset gets no way around them. Instead:

- **In demo mode `install` does nothing**, so a database that has only ever been the demo's has no triggers, and `reset!` deletes `ledger_versions` like any other table. The demo holds sample data and nobody's books.
- **No code anywhere drops or disables the triggers**, `reset!` included (the source test above holds that).
- So a database that has ever run outside the demo keeps its triggers for good, and if `DEMO_MODE` were set on it by mistake, `reset!` would fail at `ledger_versions` and its transaction would roll everything back. That is a fourth guard beside the three the reset has, and the opposite of a way around.
- A demo database later run as a hosted instance gets the triggers at its first boot.

## 5. Two designs for the history

Both start from 4.1's comparison and give every entry a **伝票番号** (per book, counted up, never reused, kept when an entry moves to another year) and an **入力日** (set by the database when the entry is first made, never updated).

### Design A (chosen): edit in place, keep every version

S7 8-9⑴. The books stay as they are: one current entry per transaction. Behind them, an append-only table receives a row for every creation, correction and deletion:

```
ledger_versions
  book_id                      the only foreign key: history outlives years, entries and accounts
  record_type, record_number   "journal_entry" + its 伝票番号, "account" + its code. Open to more types
                               ("expense", "revenue" under A2), none of which is planned
  version                      1, 2, 3 … per record
  event                        created | corrected | deleted | baseline
  recorded_at                  set by the database, never by the app
  content   (JSON)             the whole entry as it then was, read back from the database: year, date,
                               摘要, and each line's account id, code, name, side, amount. Two contents
                               are compared by account id, never by code or name, which are kept as
                               they were that day: renaming an account corrects no entry
  source_type, source_id, role what produced it (expense 123 / payment)
  trigger_type, trigger_id,    the record whose save or deletion set it off, and which of the two:
  trigger_event                Expense 12 updated, FiscalYear 3 destroyed, the Book for 期首残高;
                               empty for a manual entry
  app_version
  user_id                      who was signed in; empty for a task or a migration
  UNIQUE (book_id, record_type, record_number, version); triggers refuse UPDATE, DELETE and REPLACE
```

- Written in one place (`LedgerHistory.record`), inside the same transaction as the change, called by `JournalEntry`'s own callbacks, so every path that saves or destroys an entry records it.
- A deleted entry leaves the books; its number is retired and its last content stays in the history, reachable from a "削除された仕訳" list.
- Reading it: an entry's page lists its versions, oldest first, each with date, cause and what changed. 仕訳帳 and 総勘定元帳 gain 伝票番号 and 入力日 columns and a mark on corrected entries. The export gains the two columns and 訂正削除履歴.csv.
- Users notice nothing when editing.

### Design B: never change an entry, post 反対仕訳

S7 8-9⑵. Entries are immutable. An edit posts a reversal that names the original's number, then the new entry; a deletion posts the reversal alone.

- No separate history table: the 仕訳帳 is the history.
- But the 仕訳帳 and every 総勘定元帳 account fill with reversal pairs: each typo, each change of 按分, and the year-end 消費税 entry once per sale or expense of the year (or a rule to post it late, which is another change of behaviour). Totals stay right; the books stop being readable.
- It needs decisions A doesn't: the date of a reversal (the original's, or the day of the correction, which may fall in a year already filed), what an account rename does, and how the one-week window of 8-10 would be used to keep the noise down, which brings a clock and a rule in the user's 事務手続.
- The manual-entry form would have to change from "edit" to "correct by reversal", against the brief of keeping editing as it is.

### Recommendation

**Design A.** It is the method 8-9⑴ and the 別紙's 3⑴①A describe word for word, it leaves the books, the reports and every existing test of amounts unchanged, and it is one table and one comparison. B's only advantage is having no second table, and it pays for it in every report.

### Existing data

- The migration numbers each book's existing entries in the order the 仕訳帳 shows them (date, then id) and writes one **`baseline`** version per entry and per account: "this is what was there when the history began", dated the day of the migration.
- **入力日 of existing entries stays empty** and is shown as 記録開始前. `created_at` can't be used: it is the date of the last re-save, not of the input.
- Nothing else is rewritten. The new columns on `journal_entries` are added in place (SQLite `ALTER TABLE … ADD COLUMN`), like the earlier migrations; no table is rebuilt. The personal instance takes its snapshot first as always (`freemon:backup_before_update`), and the migration deserves a dump-and-compare test like `MoneyAccountsMigrationTest`: every entry and line the same before and after, plus one baseline row each.
- The year in progress when the upgrade lands does not qualify (3.7), nor do earlier years; they simply gain a history from that day.

## 6. Steps

Each can be merged alone. Size: **S** up to about 150 changed lines with tests, **M** 150–500, **L** more.

**Target: groups 1 and 2 deployed before 2028-01-01**, the first day of the first year claimed. Group 1 is what can never be supplied afterwards, so it is built first; whether group 2 could follow during the year is unclear (3.7), so it is not left to chance.

**Group 1: the history. Until these are deployed, none exists.**

| step | what | size |
|---|---|---|
| 1 | **Sync by comparison.** `journal_entries.role`; `JournalEntrySync` and `OpeningBalances#save` compute the entries wanted, match them to the existing ones by source and role, update what differs, leave the rest, delete what is no longer wanted. No visible change: same books, same amounts. Tests: an unchanged save keeps ids and `created_at`; the 消費税 entry is untouched when its amount didn't move; every existing posting test still passes | M |
| 2 | **Numbers, input dates and the history table.** `journal_entries.number` and `entered_at`, `books.next_entry_number`, `ledger_versions` with its triggers, `LedgerHistory.record` from `JournalEntry`'s callbacks, the baseline migration with its dump-and-compare test, a lint test that fails on a write to `JournalEntry` / `JournalEntryLine` around them, and a check at the end of every test that the journal is what its history says (`bin/rails freemon:verify_history` for real data) | L |
| 2b | **Deleting a year.** `fiscal_years#destroy` is refused, with a message, while the year has an expense, a sale or a manual journal entry. A year with automatic entries only (earlier assets' depreciation, other years' collections, last year's 消費税 payment, the 開始仕訳, which moves on) can still be deleted, each entry leaving a `deleted` version | S |
| 3 | **Accounts in the history.** A version per change of code, name or type (`cause: account_changed`), and a baseline per account | S |

**Group 2: what the user and a tax officer see. Any order after group 1, all of it before 2028-01-01.**

| step | what | size |
|---|---|---|
| 4 | **Show it.** 伝票番号 and 入力日 on 仕訳帳 and 総勘定元帳, 相手方勘定科目 on 総勘定元帳 (諸口 for several) and its 前期繰越 (A5), one 仕訳帳 (A4), an entry's history page with what each correction changed, the list of deleted entries by year, an account's history, a neutral mark on corrected entries and on those made more than two months after their date. Three languages; glossary terms 伝票番号, 入力日, 相手方勘定科目, 諸口, 前期繰越 | L |
| 5 | **Search** on both books: date range, amount range, 摘要, 伝票番号, combinable; only the rows found are shown. An object like `ExpenseFilter` | M |
| 6 | **Print.** Print styles for the two books (no sidebar, a heading with book, year and account, rows not split), and the whole 総勘定元帳 on one page of output | S |
| 7 | **Export.** 伝票番号 and 入力日 in 仕訳帳.csv (replacing 仕訳ID), 総勘定元帳.csv, 訂正削除履歴.csv | S |
| 8 | **Documents** in `docs/`, linked from the app without any claim: システム概要書 (what is stored where, how an entry is made, how history is recorded), 操作説明書, a 事務手続 template in Japanese following NTA's sample (default cycle: monthly, entered by the end of the following month; the user changes it to theirs), and a page of what the user must do themselves (届出書, cycle, retention, backups, no direct database edits). The README's "Not handled" list updated | M |

### Status (2026-12-30)

| step | status |
|---|---|
| 1 Sync by comparison | done, on main |
| 2 Numbers, input dates, the history table | done, on main |
| 2b Deleting a year | done, on main |
| 3 Accounts in the history | done, on main |
| 4 Show it | done, on main |
| 5 Search | done, on main |
| 6 Print | done, on main |
| 7 Export | done, on main |
| 8 Documents | done, on main: `docs/manual/`, shown in the app at `/manual` |
| 9 補助簿 for the 加算税 reduction | not planned |
| 10 Hash chain | not started; optional |
| 11 The 75万円 tier in the year's 設定 | not started; waits for what is open below |

Groups 1 and 2 are complete, a year ahead of 2028-01-01. Along the way the plan gained what it had not listed: a manual entry's balance check counts only the lines that remain; a manual entry can be deleted, from its edit page; the 総勘定元帳 has 前期繰越 (A5); there is one 仕訳帳 (A4); `freemon:verify_history` checks a book against its history.

### Open before step 11

Nothing in the interface or the documents says a requirement is met, and step 11 must not be built until these are settled.

1. **The questions of §8**, put to the 税務署 or a 税理士. Their answers may change code (question 7, a search by 取引先名称 on the two books; question 8, the automatically recalculated year-end entries) or only the documents (questions 1 to 6 and 9).
2. **The update on the real books.** The owner's instance has to take the migrations (a snapshot is taken first), and `freemon:verify_history` should then show no inconsistency and no entry that doesn't balance.
3. **A year of use before the first year claimed.** 2027 is the rehearsal: entries made monthly, the 事務手続の規程 filled in and kept, backups taken, and the history looked at now and then. Whatever is found wrong can still be changed, the history itself included; after 2028-01-01 it cannot without losing that year.
4. **Checks by hand that no test makes:** printing in Safari (repeated table headings, a page break per account, entries kept whole); the CSV files opened in Excel; the printed 規程 filled in by hand.
5. **What the documents leave thin**, to settle with the same adviser: the スキャナ保存 and 電子取引 rules for receipts and invoices (only the outline in 問1 was read); a hosted operator's backups and access to the database, which the app cannot describe for them.
6. **The 届出書 and the first return**: the 届出書 by 2029-03-15 for 令和10年分, naming the software; the return by e-Tax on time. Neither is the app's.
7. **Wording for step 11 itself**: the setting has to describe the conditions (届出書 filed, the 国税庁 sheet checked by the user) without advising or claiming, and its text needs the adviser's eye too.
8. **Small things known and left:** the demo's 操作説明書 opens with a sign-in sentence that isn't true there; CSV import exists only as a command and is not in the 操作説明書; the data folder is still named Freemon whatever the product is called; `config/deploy.yml` doesn't pass `FREEMON_VERSION`, so the Docker image records no version.

**Group 3: optional or last.**

| step | what | size |
|---|---|---|
| 9 | **Not planned** (decision: 75万円 only). If the 加算税 reduction is ever wanted (A2): versions for expenses and sales themselves (`record_type: expense / revenue`, the same table), the 伝票番号 on their rows, a "no 支払先" filter, 資産名 search on 減価償却費の計算 | M |
| 10 | Optional: a hash chain over `ledger_versions` and `freemon:verify_history`. No source asks for it | S |
| 11 | **Last, after §8 is answered:** offer the 75万円 tier on the year's 設定 for 2027 on (`TaxRules`' `blue_deductions`, `blue_deduction_tier_not_offered`, `FiscalYear#blue_deduction_limit`), as a setting the user turns on by stating they have filed the 届出書 and checked the NTA sheet. The wording describes the conditions and claims nothing | S |

## 7. Summary of the gaps

1. No history of corrections or deletions, and the posting code destroys it by design (B1, 4.1).
2. No stable entry number and no input date (B3, C1).
3. Account changes silently rewrite how past entries read (4.3).
4. No search on 仕訳帳 or 総勘定元帳 (D1); the CSV export covers the waived part only once it carries numbers and history (D3).
5. 総勘定元帳 lacks 相手方勘定科目 (A3) and a 前期繰越 (A5), and can't be printed whole; no print styles (D4). There are two 仕訳帳 pages (A4).
6. No システム概要書, 操作説明書 or 事務手続 template (E1–E3).
7. The user's own: 届出書, the 事務手続 document, entering within two months, seven years' retention, e-Tax on time.

## 8. Unclear in the sources: questions for the 税務署 or a 税理士

To be asked before step 11 and before any wording reaches users. Written to be sent as they are; 「本ソフト」 is Freemon.

**前提（質問に添える説明）**

個人事業主（青色申告・複式簿記・e-Tax）が、自分で開発した、または無償で公開されている会計ソフト（以下「本ソフト」、JIIMA認証なし）で仕訳帳と総勘定元帳を作成し、令和10年分から優良な電子帳簿として75万円の青色申告特別控除の適用を受けたいと考えています。本ソフトは、仕訳を直接訂正・削除でき、その都度、訂正・削除前の内容と訂正・削除の内容を別の記録に自動的に保存します（取扱通達8-9⑴の方法）。各仕訳には入力日と伝票番号が自動的に付き、これらは変更できません。

**質問**

1. **年の途中の機能追加**　課税期間の初日から訂正・削除・追加入力の履歴は確保しているが、検索機能、帳簿の印刷機能、操作説明書などをその年の途中で整えた場合、その年分について「最初の記録段階から一貫して」規則第5条第4項の要件を満たしていることになりますか。（お問合せの多いご質問 追5、措置法施行規則第9条の6第3項）
2. **年初に記録がない場合の導入時期**　1月1日より後に要件を満たすソフトを導入したが、その時点でその年の取引を一件も入力しておらず、その年の最初の記録から要件を満たしている場合、その年分は適用を受けられますか。
3. **年の中途の開業**　年の中途に事業を開始し、開業の日から要件を満たして帳簿を備え付けた場合、過少申告加算税の軽減措置（一問一答 問44）と同じく、75万円の青色申告特別控除もその年分から適用を受けられますか。
4. **データベースへの直接のアクセス**　本ソフトを自分のパソコンやサーバーで動かす場合、利用者は技術的にはソフトを介さずデータベースのファイルを直接書き換えることができます。ソフトを通じた訂正・削除はすべて履歴が残り、事務手続を明らかにした書類に「帳簿の入力・訂正は本ソフトでのみ行う」と定めていれば、訂正削除の履歴の確保の要件を満たしますか。ほかに求められる措置はありますか。
5. **第三者が運用するサーバー**　他の人が運用するサーバー上の本ソフトを利用する場合（運用者は技術的にはデータベースにアクセスできます）、上記4と同じ考え方でよいですか。また、この利用は「電子計算機処理の委託」に当たり、契約書の備付けが必要ですか。（チェックシート別紙 1⑶）
6. **システム関係書類**　無償で公開されているソフトを自分で導入して使う場合、チェックシート別紙1⑴の「市販のプログラムを使用する場合」と同じく、システムの概要書や開発関係書類の備付けは不要ですか（規則第2条第2項第1号の「保存義務者が開発したプログラム以外のプログラム」に当たるか）。自分で開発したソフトを使う場合に備え付ける書類として、公開されているソースコードとシステム概要書で足りますか。
7. **仕訳帳の検索項目**　チェックシート別紙2⑵は「各帳簿の検索の条件に取引年月日、取引金額及び取引先名称を設定して検索できる」としていますが、取扱通達8-14は仕訳帳の記録項目を取引年月日と取引金額、総勘定元帳を記載年月日と取引金額としています。仕訳帳と総勘定元帳について、取引先名称による検索は必要ですか。摘要欄の文字列で検索できれば足りますか。
8. **自動で再計算される決算仕訳**　消費税の未払計上や減価償却費の仕訳は、取引を入力・訂正するたびに本ソフトが金額を自動で計算し直します。その都度の変更を訂正の履歴として残していれば問題ありませんか。
9. **補助簿に当たるか（参考）**　本ソフトの経費の一覧、売上の一覧、減価償却の明細の画面は、仕訳のもとになる入力データを表示するものです。過少申告加算税の軽減措置の適用を受けない場合、これらについて優良な電子帳簿の要件を満たす必要はないという理解でよいですか。

Each maps to a point above: 1 and 2 to 3.7, 3 to 3.7, 4 and 5 to 4.4 and E4, 6 to E1, 7 to D1, 8 to 4.2, 9 to A2.
