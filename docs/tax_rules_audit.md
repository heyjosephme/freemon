# Tax rules audit

Checked 2026-12-15 against official pages only (nta.go.jp, mof.go.jp, e-gov, soumu.go.jp, mhlw.go.jp, 東京都主税局, 特別区 sites, smrj.go.jp, ideco-koushiki.jp). This is a report: no code was changed.

- **"unsure"** means not confirmed on an official page. No value here is filled in from memory.
- **Enacted law behind the changes:**
  - 令和7年度改正: 所得税法等の一部を改正する法律（令和7年法律第13号）, 公布 2025-03-31.
  - 令和8年度改正: 令和8年法律第12号, 成立・公布 2026-03-31. The 所得税 parts apply from 令和8年分 (施行 2026-12-01).
- **令和9年度税制改正大綱 is not published yet:** mof.go.jp shows only the ministries' 要望 as of 2026-08-31. Re-check this audit when it appears, usually in late December.
- **Locale line numbers** are those of `config/locales/ja/`. The same keys exist in `en` and `zh-CN`, sometimes on other lines.
- **Columns are by income year (年分).** 住民税 and 国保 for 令和N年分 are levied in 令和(N+1)年度. Those rows give the 年度 in brackets.

## 1. Inventory and verification

### 所得税

| rule | file:line | current value in code | 令和6年分 | 令和7年分 | 令和8年分 | 令和9年分～ | status | source |
|---|---|---|---|---|---|---|---|---|
| 基礎控除 | `app/services/income_tax_calculator.rb:4` (used at :63); duplicate `app/views/deductions/index.rb:16` | 480,000 flat | 48万 if 合計所得 ≤2,400万; 32万 / 16万 / 0 above | ≤132万: 95万 · ≤336万: 88万 · ≤489万: 68万 · ≤655万: 63万 · ≤2,350万: 58万 · ≤2,400万: 48万 · then 32 / 16 / 0 | ≤489万: **104万** · ≤655万: 67万 · ≤2,350万: 62万 · ≤2,400万: 48万 · then 32 / 16 / 0 | 令和9年分 same as 令和8年分. 令和10年分～: ≤132万: 99万 · ≤2,350万: 62万 · then 48 / 32 / 16 / 0. From 令和10年分 the law's 附則101条 says the government reviews it every 2 years by CPI (no automatic formula) | **outdated** | [NTA 1199](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/1199.htm), [MOF 法律案要綱](https://www.mof.go.jp/about_mof/bills/221diet/st080220y.pdf) |
| 給与所得控除 | `app/models/salary_income.rb:4-11` | 令和2〜6年分 table: 55万 to 162.5万 · 40%−10万 · 30%+8万 · 20%+44万 · 10%+110万 · 195万 cap | as code | min **65万** up to 190万; 190万–360万 30%+8万; rest unchanged | min **74万** up to 220万; 220万–360万 30%+8万; rest unchanged | 令和9年分 same as 令和8年分. 令和10年分～ min 69万 (the +5万 is for 令和8・9年 only). Where the 30% band starts in 令和10 is unsure | **outdated** | [NTA 1410](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/1410.htm), [要綱](https://www.mof.go.jp/about_mof/bills/221diet/st080220y.pdf) |
| 給与所得 under 660万 by 所得税法別表第五 | `app/models/salary_income.rb:23-29` | formula only | 別表第五 applies (it rounds income in steps, so the formula is slightly off) | same | same | — | unsure (only that 別表第五 applies was read; the size of the difference wasn't checked) | [NTA 1410](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/1410.htm) |
| 所得税 brackets 5–45% and 控除額 | `app/services/income_tax_calculator.rb:9-17` | 195万 / 330万 / 695万 / 900万 / 1,800万 / 4,000万; 0 / 97,500 / 427,500 / 636,000 / 1,536,000 / 2,796,000 / 4,796,000 | same (平成27年分以後) | same | same | no change found | ok | [NTA 2260](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/2260.htm) |
| 課税所得 rounded down to ¥1,000 | `app/services/income_tax_calculator.rb:73` | ✓ | ✓ | ✓ | ✓ | ✓ | ok | [NTA 2260](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/2260.htm) |
| 復興特別所得税 | `app/services/income_tax_calculator.rb:19`; duplicate `app/services/tax_saving_simulator.rb:14`; label `config/locales/*/filing.yml:48` ("復興特別所得税 (2.1%)") | 2.1% | 2.1% | 2.1% | 2.1% | 令和9年分～: 復興 1.1% + 防衛特別所得税 1%, still 2.1% in all (enacted, 令和8年法律第12号) | year-dependent (the amount stays right; the label is wrong from 令和9年分) | [NTA 2260 ※3](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/2260.htm), [要綱](https://www.mof.go.jp/about_mof/bills/221diet/st080220y.pdf) |
| 青色申告特別控除 | `app/services/income_tax_calculator.rb:6`; enum `app/models/fiscal_year.rb:11`; labels `config/locales/*/models.yml:60-61` | 65万 / 10万 / 0. **No 55万 tier** | 65万 (e-Tax or 優良電子帳簿) / 55万 (paper, 正規の簿記) / 10万 | same | same | 令和9年分～ (enacted): 75万 (優良電子帳簿 etc. + 届出) / 65万 (正規の簿記 + e-Tax) / 10万. Paper filing gets at most 10万, and 簡易簿記 filers with 前々年 收入 >1,000万 lose the 10万 | **outdated** (55万 tier missing; 令和9年分 tiers coming) | [NTA 2072](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/2072.htm), [NTA flowchart](https://www.nta.go.jp/taxes/shiraberu/shinkoku/kojin_jigyo/0026011-122.pdf), [要綱](https://www.mof.go.jp/about_mof/bills/221diet/st080220y.pdf) |
| 所得金額調整控除 | not implemented | — | applies to salary >850万 with a dependent under 23 or 特別障害者, and to salary plus pension | same | same | — | missing (only for those cases) | [NTA 1411](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/1411.htm) |
| 確定申告 deadlines | `app/models/fiscal_year.rb:19` | 3/15 (所得税), 3/31 (消費税), with no weekend shift | unsure (not checked) | 2026-03-16 (Mon; 3/15 was a Sunday) / 2026-03-31 | 2027-03-15 (Mon) / 2027-03-31 (Wed) | weekends and holidays move to the next 開庁日 | year-dependent (wrong when the 15th is a weekend, as in 令和7年分) | [NTA 納期限](https://www.nta.go.jp/taxes/nozei/nofu/24200042/noufu_kigen.htm) |

### 消費税

| rule | file:line | current value in code | 令和6年分 | 令和7年分 | 令和8年分 | 令和9年分～ | status | source |
|---|---|---|---|---|---|---|---|---|
| 納税義務 (免税事業者 if 基準期間 ≤1,000万 and not registered; also 特定期間) | not modelled: `app/services/consumption_tax_calculator.rb` always computes tax, which then becomes 租税公課 and part of the reserve | always taxable | 1,000万 | 1,000万 | 1,000万 | — | missing | [NTA 6501](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shohi/6501.htm) |
| Tax rate on sales | `app/services/consumption_tax_calculator.rb:19`; duplicates `app/models/revenue.rb:25` and the list column in `app/views/revenues/index.rb:38,68` | every sale at 10/110 | 10% (7.8+2.2), 8% reduced (6.24+1.76) | same | same | A bill to tax food at 1% from 2027-04-01 to 2029-03-31 went to the Diet on 2026-10-09; **whether it was enacted is unsure** | unsure (8% sales aren't separated; 課税標準額 rounding isn't modelled and wasn't checked) | [NTA 6303](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shohi/6303.htm), [NTA 税率引下げ](https://www.nta.go.jp/taxes/shiraberu/zeimokubetsu/shohi/keigenzeiritsu/zeiritsuhikisage.htm) |
| Document line rates | `app/models/document_line.rb:7`; duplicate `app/javascript/controllers/document_form_controller.js` (RATES) | 10 / 8 / 対象外 | 10 / 8 | same | same | as above (food rate bill unsure) | ok | [NTA 6303](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shohi/6303.htm) |
| Input tax under 本則 | `app/services/consumption_tax_calculator.rb:23-24`; duplicate `app/models/expense.rb:83` | invoice-eligible purchases only, all at 10/110 | 10% / 8% | same | same | — | ok for 10% purchases; 8% purchases are not separated | [NTA 6303](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shohi/6303.htm) |
| 経過措置: credit on purchases from non-invoice suppliers | `app/services/consumption_tax_calculator.rb:25-26` (counted, then credited at 0%) | **0%** | 80% | 80% | 80% to 2026-09-30, then **70%** | 令和9年分 70% · 令和10年分 70% / 50% (split at 10/1) · 令和11年分 50% · 令和12年分 50% / 30% · 令和13年分 30% / 0%. Cap of ¥1億 a year per supplier from 令和9年分 (was 10億) (enacted) | **outdated** | [MOF 解説 pp.848-849](https://www.mof.go.jp/tax_policy/tax_reform/outline/fy2026/explanation/PDF/p0823-0860.pdf) |
| 簡易課税 みなし仕入率 | `app/services/consumption_tax_calculator.rb:4` | 50% (第5種) for everyone | unsure (no amendment found; only the 令和8年4月1日現在 page was read) | unsure (same reason) | 90 / 80 / 70 / 60 / 50 / 40 by 第1〜6種 | no change in the 令和8 amendment | ok only for 第5種 (most freelance services). 第4種 (60%) businesses get too much tax, 第6種 (40%) too little | [NTA 6505](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shohi/6505.htm) |
| 簡易課税 eligibility (基準期間 ≤5,000万, 届出 before the year starts, 2 years minimum) | not modelled: `consumption_tax_calculator.rb:38-43` picks the cheapest of the three methods | always allowed | 5,000万 + 届出 | same | same | From periods ending on or after 2026-10-01, after a year on the 2割 or 3割特例 the 届出 may be filed by the next year's 申告期限 | missing | [NTA 6505](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shohi/6505.htm), [NTA 改正特集](https://www.nta.go.jp/taxes/shiraberu/zeimokubetsu/shohi/keigenzeiritsu/invoice-review/pdf/0026004-099-01-2.pdf) |
| 2割特例 | `app/services/consumption_tax_calculator.rb:5,35`; glossary `config/glossary.yml:219-220` | 20% of output tax, every year, for everyone | yes | yes | yes (**last year**) | **not available** from 令和9年分 | year-dependent. Also missing its eligibility: a former 免税事業者 that registered for invoices, 基準期間 ≤1,000万 | [NTA 2割特例](https://www.nta.go.jp/publication/pamph/shohi/kaisei/202304/01.htm) |
| 3割特例 | not implemented | — | — | — | — | 令和9年分 and 令和10年分: tax = 30% of output tax, for individuals only. Needs registration, 基準期間 ≤1,000万 and 特定期間 ≤1,000万 (enacted, 平成28年改正法附則51の3). Not available from 令和11年分 | missing (from 令和9年分) | [NTA 3割特例](https://www.nta.go.jp/taxes/shiraberu/zeimokubetsu/shohi/keigenzeiritsu/invoice-review/pdf/0026002-095.pdf) |

### 源泉徴収 (請求書)

| rule | file:line | current value in code | 令和6年分 | 令和7年分 | 令和8年分 | 令和9年分～ | status | source |
|---|---|---|---|---|---|---|---|---|
| 報酬・料金: 10.21% up to 100万, 20.42% above | `app/services/document_totals.rb:12-14`; duplicates `app/javascript/controllers/document_form_controller.js:12,181-182`, `config/locales/*/documents.yml:65` | 10.21% / 20.42% / 100万 | same | same | same | unchanged: 2.1% surtax in total, now 復興 1.1% + 防衛 1%. Only the name changes, to 所得税・防衛特別所得税・復興特別所得税 | ok | [NTA 2795](https://www.nta.go.jp/taxes/shiraberu/taxanswer/gensen/2795.htm), [NTA 防衛 pamphlet](https://www.nta.go.jp/publication/pamph/pdf/0026005-024_02.pdf) |
| Base excludes 消費税 shown separately | `app/services/document_totals.rb:39-41` | tax-exclusive subtotal | allowed | same | same | — | ok | [NTA 6929](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shohi/6929.htm) |

### 減価償却

| rule | file:line | current value in code | 令和6年分 | 令和7年分 | 令和8年分 | 令和9年分～ | status | source |
|---|---|---|---|---|---|---|---|---|
| 少額の減価償却資産 | `app/models/expense.rb:43`; text `config/locales/*/expenses.yml:11,38,42`, `models.yml:46,142` | under ¥100,000 | 10万 | 10万 | 10万 | no change found | ok | [NTA 2100](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/2100.htm) |
| 一括償却資産 | `app/models/expense.rb:44,211`; text `models.yml:47,143` | ¥100,000 to under ¥200,000, a third a year | same | same | same | no change found | ok | [NTA 2100](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/2100.htm) |
| 少額減価償却資産の特例: limit | `app/models/expense.rb:45-48,120`; text `expenses.yml:42`, `models.yml:48,144-145`, `reports.yml:63` | under 30万 before 2026-04-01, under 40万 from then | 30万 | 30万 | 30万 for purchases to 3/31, 40万 from 4/1 | 40万 for purchases up to **2029-03-31**, after which the special rule ends unless extended. The code has no end date | ok (the end date isn't in the code) | [e-Gov 措法28条の2](https://laws.e-gov.go.jp/api/2/law_data/332AC0000000026), [NTA 2100](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/2100.htm) |
| 少額特例: yearly cap | `app/models/expense.rb:49`; `app/views/fiscal_years/depreciation.rb:42`; text `fiscal_year.rb:94`, `models.yml:147`, `reports.yml:57` | 300万 | 300万 | 300万 | 300万 | 300万 | ok (the cap is prorated by month in a year the business starts or closes; not modelled) | [e-Gov 措法28条の2](https://laws.e-gov.go.jp/api/2/law_data/332AC0000000026) |
| 少額特例: 青色 only, employee limit | `app/models/expense.rb:171,197` (青色 only) | employees not checked | 青色, ≤500 employees (old text not read: unsure) | same (unsure) | ≤**400** employees (措令18条の5①, current text); the start date for individuals is unsure | ≤400 | ok for a freelancer | [e-Gov 措法28条の2](https://laws.e-gov.go.jp/api/2/law_data/332AC0000000026) |
| 定額法 償却率 | `app/models/expense.rb:145` | ceil(1000 / 耐用年数) ‰ | all 99 rows of 別表第八 match | same | same | same | ok | [e-Gov 耐用年数省令](https://laws.e-gov.go.jp/api/1/lawdata/340M50000040015) |
| ¥1 left on the books | `app/models/expense.rb:218` | 1円 | 1円 | 1円 | 1円 | 1円 | ok | [NTA 2106](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/2106.htm) |
| First year counted by month | `app/models/expense.rb:151,217` | (13 − month) / 12 | — | — | — | — | unsure (not checked this time) | — |
| 耐用年数 accepted | `app/models/expense.rb:201,205` | 2–50 | the tables go to 100 | | | | ok as an app limit (not a rule) | — |

### 償却資産税 (固定資産税)

Columns are the fiscal year the app computes from. 令和N年分 assets are taxed in 令和(N+1)年度.

| rule | file:line | current value in code | 令和6年分 (R7年度) | 令和7年分 (R8年度) | 令和8年分 (R9年度) | later | status | source |
|---|---|---|---|---|---|---|---|---|
| 標準税率 | `app/services/fixed_asset_tax_estimator.rb:13`; text `reports.yml:89,116` | 1.4% | 1.4% | 1.4% | 1.4% | — | ok | [東京都主税局](https://www.tax.metro.tokyo.lg.jp/kazei/work/shokyak_sis) |
| 免税点 | `app/services/fixed_asset_tax_estimator.rb:16-18,49`; text `reports.yml:116` | 150万 before 2027年度, 180万 from it | 150万 | 150万 | **180万** | 180万 | ok (the 公布 date of the 地方税法 amendment is unsure; soumu states it as law) | [総務省](https://www.soumu.go.jp/main_sosiki/jichi_zeisei/czaisei/czaisei_seido/149767_08.html), [改正要綱](https://www.soumu.go.jp/main_content/001060865.pdf) |
| Valuation: half a year at the first assessment, then ×(1−r), floor 5% | `app/services/fixed_asset_tax_estimator.rb:20,33,37-47`; text `reports.yml:110,115` | as stated | same | same | same | — | ok | [東京都主税局](https://www.tax.metro.tokyo.lg.jp/kazei/work/shokyak_sis) |
| 減価率 table, 2–50 years | `app/services/fixed_asset_tax_estimator.rb:23-26` | 0.684 … 0.045 | all 49 match | same | same | — | ok (checked against municipal copies, not the 告示 itself) | [伊丹市 table](https://www.city.itami.lg.jp/material/files/group/14/genkarituhyou.pdf) |
| Declaration by 1/31 | `app/services/fixed_asset_tax_estimator.rb:92-95` | 1/31, moved to the next weekday | 1/31 | 1/31 | 1/31 | — | ok | [東京都主税局](https://www.tax.metro.tokyo.lg.jp/kazei/work/shokyak_sis) |
| What is exempt (under 10万 expensed, 一括, software) | `app/models/expense.rb:60`; text `reports.yml:82,113-114` | as stated | — | — | — | — | unsure (not checked this time) | — |
| Rounding (base to ¥1,000, tax to ¥100) | `app/services/fixed_asset_tax_estimator.rb:63,79` | as stated | — | — | — | — | unsure | — |

### 住民税 (東京23区)

| rule | file:line | current value in code | 令和6年分 (R7年度) | 令和7年分 (R8年度) | 令和8年分 (R9年度) | later | status | source |
|---|---|---|---|---|---|---|---|---|
| 所得割 rate | `app/services/resident_tax_estimator.rb:11`; duplicates `app/services/tax_saving_simulator.rb:15`, `config/locales/*/filing.yml:79,89` | 10% | 10% (区6 + 都4) | 10% | no change found | — | ok | [練馬区 区税つうしん2026](https://www.city.nerima.tokyo.jp/kurashi/zei/others/kuzeitushin.files/kuzeistuushin2026.pdf) |
| 均等割 + 森林環境税 | `app/services/resident_tax_estimator.rb:12`; text `filing.yml:79` | 5,000 | 5,000 (区3,000 + 都1,000 + 森林1,000) | 5,000 | no change found | — | ok | same |
| 基礎控除 (住民税) | `app/services/resident_tax_estimator.rb:13`; text `filing.yml:79` | 430,000 flat | 43万 if 合計所得 ≤2,400万; 29万 / 15万 / 0 above | same (令和7 and 令和8 reforms left it alone) | unsure: the 令和8 大綱 says it will be reviewed; not decided yet | — | ok (the tiers above 2,400万 aren't modelled) | [総務省 資料](https://www.soumu.go.jp/main_content/001082565.pdf), [練馬区 改正](https://www.city.nerima.tokyo.jp/kurashi/zei/jyuminzei/seido/8zeiseikaisei.html) |
| 給与所得控除 (住民税) | reuses `SalaryIncome#salary_deduction` through `@it[:total_income]` | the 所得税 table | 55万 min | 65万 min (from 令和8年度) | 74万 min (69万 + 5万 for 令和9・10年度) | 令和11年度～ 69万 | outdated now, but correct once the 所得税 table is fixed: both use the same minimum for these years | [総務省 事務連絡 2026-01-21](https://www.soumu.go.jp/main_content/001053325.pdf), [練馬区](https://www.city.nerima.tokyo.jp/kurashi/zei/jyuminzei/seido/8zeiseikaisei.html) |
| 調整控除 | `app/services/resident_tax_estimator.rb:14,30` | 2,500 flat | ≤200万 課税: 5% × min(人的控除差, 課税所得); above: 5% × (差 − (課税所得 − 200万)), at least 2,500; 0 above 合計所得 2,500万. 基礎控除 counts as a 5万 差 | same | same | — | ok in the common case. Too high when 課税所得 < 5万 (e.g. 30,000 gives 1,500), and wrong above 2,500万 | [練馬区 区税つうしん2026](https://www.city.nerima.tokyo.jp/kurashi/zei/others/kuzeitushin.files/kuzeistuushin2026.pdf) |
| 非課税 (single person, 23区: 合計所得 ≤45万) | not modelled: `resident_tax_estimator.rb:31` charges 均等割 whenever 課税所得 > 0 | — | 45万 | 45万 | unsure | — | missing (edge case) | same |
| 課税所得 rounded down to ¥1,000 | `app/services/resident_tax_estimator.rb:28` | ✓ | ✓ | ✓ | ✓ | — | ok (the further ¥100 rounding step is unsure) | same |

### 国民健康保険 (特別区 common rates)

Each cell is 所得割 / 均等割 / 賦課限度額. Columns are by income year; 国保 for 年度 N is based on the income of N−1.

| rule | file:line | current value in code | 令和6年分 (R7年度) | 令和7年分 (R8年度) | 令和8年分 (R9年度) | status | source |
|---|---|---|---|---|---|---|---|
| 医療(基礎)分 | `app/services/health_insurance_estimator.rb:14` | 7.71% / 47,300 / 650,000 | 7.71% / 47,300 / **66万** | 7.51% / 47,600 / 67万 | unsure. The national cap is proposed at 69万 (医療保険部会 2026-11-11; the 政令 isn't out yet) | **outdated** (the cap is 令和6年度's; the rest is 令和7年度's) | [新宿区](https://www.city.shinjuku.lg.jp/hoken/hoken01_001028.html), [MHLW 案](https://www.mhlw.go.jp/content/12401000/001768124.pdf) |
| 後期高齢者支援金分 | `app/services/health_insurance_estimator.rb:15` | 2.69% / 16,800 / 240,000 | 2.69% / 16,800 / **26万** | 2.80% / 17,600 / 26万 | unsure (cap proposed at 27万) | **outdated** | same |
| 介護分 (ages 40–64) | `app/services/health_insurance_estimator.rb:16` | **2.29%** / 16,600 / 170,000 | 2.25% / 16,600 / 17万 | 2.43% / 17,800 / 17万 | unsure (cap proposed to stay 17万) | **outdated** (2.29% matches no year) | same |
| 子ども・子育て支援金分 (new from 令和8年度) | not implemented | — | — | 0.27% / 1,873 per person aged 18+ / 3万 | unsure | missing | [新宿区](https://www.city.shinjuku.lg.jp/hoken/hoken01_001028.html), [MHLW 通知](https://www.mhlw.go.jp/web/t_doc?dataId=00tc9681&dataType=1&pageNo=1) |
| Base = 総所得金額等 − 43万 | `app/services/health_insurance_estimator.rb:11,24` | 430,000 | 43万 (if 合計所得 ≤2,400万) | same | follows the 住民税 基礎控除 (unsure) | ok | [新宿区](https://www.city.shinjuku.lg.jp/hoken/hoken01_001028.html) |
| For reference, 令和5年分 (R6年度) | — | — | 8.69% / 49,100 / 65万 · 2.80% / 16,500 / 24万 · 2.16% / 16,500 / 17万 | | | | [新宿区](https://www.city.shinjuku.lg.jp/hoken/hoken01_001028.html) |

### 節税シミュレーター limits

| rule | file:line | current value in code | 令和6年分 | 令和7年分 | 令和8年分 | 令和9年分～ | status | source |
|---|---|---|---|---|---|---|---|---|
| 小規模企業共済 | `app/services/tax_saving_simulator.rb:28` | 840,000 a year | 7万/月 | 7万/月 | 7万/月 | no change found | ok | [中小機構](https://skyosai.smrj.go.jp/article02/) |
| iDeCo, 第1号被保険者 | `app/services/tax_saving_simulator.rb:29`; text `config/locales/*/models.yml:131` ("月6.8万円") | 816,000 a year | 68,000/月 | 68,000/月 | 68,000/月 to November, **75,000 from 2026-12-01**: 823,000 a year (computed, not an official figure) | 75,000/月 = 900,000 a year, shared with 国民年金基金 and 付加保険料 (74,000 with 付加保険料) | **outdated** | [MHLW](https://www.mhlw.go.jp/web_magazine/column/20261020.html), [iDeCo公式](https://www.ideco-koushiki.jp/library/pdf/notice202612-01.pdf) |
| 経営セーフティ共済 | `app/services/tax_saving_simulator.rb:30` | 2,400,000 a year | 20万/月, 800万 in total; 必要経費 against 事業所得 | same | same | — | ok (the 800万 total isn't modelled, nor the rule that rejoining within 2 years of leaving on or after 2024-10-01 isn't deductible) | [中小機構](https://kyosai-web.smrj.go.jp/customer/tkyosai/installment/), [再加入](https://www.smrj.go.jp/kyosai/tkyosai/news/2024/aihbak0000001tdr.html) |

### 所得控除 the user types in (no rule in code)

`Deduction` amounts (`app/models/deduction.rb`, summed in `fiscal_year.rb:129-131`) go straight into both 所得税 and 住民税 as 所得控除. Nothing tells the user what to type.

| rule | file:line | in code | official rule | status | source |
|---|---|---|---|---|---|
| 寄附金控除 (ふるさと納税) | `app/models/deduction.rb:11` | the amount as typed | min(寄附金, 総所得金額等 × 40%) − 2,000 | not modelled. If the donation itself is typed, the deduction is overstated by ¥2,000. On the 住民税 side ふるさと納税 is mostly a 税額控除, so the 住民税 estimate is too high (unsure: the 住民税 rule wasn't checked on an official page) | [NTA 1150](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/1150.htm) |
| 生命保険料控除 | `app/models/deduction.rb:9` | the amount as typed | 4万 per category, 12万 in total (new contracts). For 令和8・9年分, 新生命保険料 up to 6万 with a dependent under 23 | not modelled (the 住民税 caps differ and weren't checked: unsure) | [NTA 1140](https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/1140.htm) |

## 2. What is wrong for the filing due 2027-03-15

The return due 2027-03-15 is the one for **令和8年分**. The one for 令和7年分 was due 2026-03-16. The list below is for 令和8年分; where 令和7年分 differs, it says so. Order is by how much each changes a typical user's figures. "Typical" means a blue-return freelancer with 事業所得 of about ¥3–5M who registered for invoices from 免税, has little or no salary, and lives in 23区.

1. **基礎控除: 48万 instead of 104万.**
   - The 104万 is for 合計所得 ≤489万. From 489万 to 655万 it is 67万, and up to 2,350万 it is 62万.
   - At 合計所得 ≤489万, 課税所得 is ¥560,000 too high, so 所得税 is overstated by about ¥28,600 (5% bracket) to ¥57,200 (10% bracket), including 2.1%.
   - Above that, the difference is ¥190,000 or ¥140,000 of deduction.
   - The deductions page shows 480,000 as well (`deductions/index.rb:16`).
   - For 令和7年分 the figures are 95万, 88万, 68万, 63万 or 58万 instead.
   - 住民税 and 国保 are unaffected: they stay at 43万.
2. **消費税 never asks whether it applies, or which method the user may use.**
   - **For a 免税事業者**, the app still computes the 2割特例 tax and reserves it, then deducts it as 租税公課. Sales of ¥5.5M give a phantom ¥100,000.
   - **For someone not eligible for the 2割特例** (基準期間 >1,000万, or taxable for another reason) who hasn't filed a 簡易課税 届出, 本則 is the only legal method. The app may recommend a method the user can't use.
   - For the typical user above, the 2割特例 is right for 令和8年分, and it is its last year.
3. **給与所得控除: the 令和2〜6年分 table** (only for users who also have salary).
   - For 令和8年分 the minimum is 74万 up to ¥2.2M of salary, and the 40% band is gone.
   - At salary ¥1.625M the deduction is ¥190,000 too low, and the gap closes to 0 at ¥2.2M.
   - The same 74万 applies to the 令和9年度 住民税 and therefore to 国保's base, so all three are overstated.
   - For 令和7年分: 65万 up to ¥1.9M.
4. **青色申告特別控除: no 55万 tier.**
   - A paper filer who chooses 65万 gets ¥100,000 too much deduction. That understates 所得税, 住民税 and 国保 by roughly ¥20,000–40,000 together.
5. **国保 constants are a mix of 令和6年度 and 令和7年度, and the 介護分 rate is wrong in every year.**
   - The estimate for 令和8年分 income (令和9年度) can only use 令和8年度 rates until 特別区 publishes new ones.
   - Against those rates the app is low by about ¥9,000 at a ¥3.57M base: 7.51 + 2.80 + 0.27% against 10.40%, plus higher 均等割 and the new 子ども分.
   - For high incomes the caps are ¥70,000 low: 65→67万, 24→26万, plus the new 3万.
   - This doesn't change the tax return, but it does change the 納税準備 figure.
6. **No credit for purchases from non-invoice suppliers.**
   - 本則 should credit 80% of their tax (70% from 2026-10-01). The app credits 0%.
   - This only matters when 本則 is the method in use, so it can change which method is recommended.
7. **簡易課税 fixed at 50%.** This is right for 第5種 (services). Other 事業区分 get the wrong figure, from 90% down to 40%.
8. **iDeCo limit** in the simulator: ¥816,000 against ¥823,000 for 令和8年分. The note "月6.8万円" is out of date from 2026-12.
9. **Edge cases:**
   - 住民税 調整控除 when 課税所得 is under 5万.
   - The 非課税 line (45万) isn't modelled.
   - 基礎控除 tiers above 合計所得 2,400万 for 住民税 and 国保 aren't modelled.
   - 所得金額調整控除 isn't implemented.
   - 8% sales are taxed at 10/110.
   - ふるさと納税 is typed in raw.
   - 復興特別所得税 is right for 令和8年分 at 2.1%, as are the 源泉徴収 rates, asset thresholds and 償却資産税.
   - Deadlines: 2027-03-15 and 2027-03-31 fall on weekdays, so the fixed dates are right for 令和8年分. For 令和7年分 the app showed 3/15, a Sunday, instead of 3/16.

**Already known for 令和9年分, so the app is wrong from the first day it is used for 2027:**
- The 2割特例 ends; the 3割特例 replaces it (令和9・10年分).
- The 経過措置 drops to 70%, with a ¥1億 cap per supplier.
- 青色申告特別控除 becomes 75万 / 65万 / 10万, and 65万 now needs e-Tax.
- The surtax is labelled 復興 1.1% + 防衛 1%.
- The iDeCo limit is ¥900,000.
- The 少額特例 ends for purchases after 2029-03-31.
- 国保 and the 住民税 基礎控除 for 令和9年度 are not published yet.

## 3. Proposal: year-aware rules (not implemented)

**One plain Ruby lookup, `TaxRules`, keyed by year, with no gem and no database table.**

```ruby
# app/models/tax_rules.rb (a sketch)
module TaxRules
  # One entry per 年分, each written as the changes from the year before.
  INCOME = {
    2024 => { basic_deduction: [[24_000_000, 480_000], [24_500_000, 320_000], [25_000_000, 160_000]],
              salary_deduction_minimum: 550_000, blue_deductions: { blue_65: 650_000, blue_55: 550_000, blue_10: 100_000 }, ... },
    2025 => { basic_deduction: [[1_320_000, 950_000], [3_360_000, 880_000], ...], salary_deduction_minimum: 650_000, ... },
    2026 => { basic_deduction: [[4_890_000, 1_040_000], [6_550_000, 670_000], ...], salary_deduction_minimum: 740_000, ... },
    2027 => { consumption_special: { rate_percent: 30 }, blue_deductions: { blue_75: 750_000, blue_65: 650_000, blue_10: 100_000 }, ... }
  }
  # 住民税 and 国保 are keyed by the 年度 they are levied in (income year + 1).
  RESIDENT = { 2025 => {...}, 2026 => {...} }
  HEALTH   = { 2025 => {...}, 2026 => {...} }

  Rules = Data.define(:year, :values, :estimated)   # estimated: true when borrowed from an earlier year

  def self.income(year) = lookup(INCOME, year)
  def self.resident(year) = lookup(RESIDENT, year + 1)
  def self.health(year) = lookup(HEALTH, year + 1)
end
```

**How it is used:**
- **Each year carries forward.** An entry lists only what changed; `lookup` merges every entry up to the requested year. A year past the end of the table gets the latest values with `estimated: true`.
- **The calculators ask for their rules.** `IncomeTaxCalculator` takes `TaxRules.income(fiscal_year.year)`, and the same goes for `SalaryIncome`, `ConsumptionTaxCalculator`, `ResidentTaxEstimator`, `HealthInsuranceEstimator` and `TaxSavingSimulator`. Each passes `estimated` through in its result hash.
- **One warning.** The tax summary, reserve and simulator pages, and the dashboard's reserve, show one message: "The rules for 2027 aren't known yet; this uses 2026's." The text goes in the locale files.
- **Rules that change on a date, not by year, stay as they are.** Three already do: the 少額特例 limit by purchase date, the 償却資産税 免税点 by 年度, and the 経過措置 by purchase date. Move them into the same file so every rule is in one place.
- **Remove the duplicates.**
  - The deductions view reads `basic_deduction` from the calculator's result, not 480_000.
  - The document form's JavaScript gets the withholding rates through `data-*-value` attributes, as it already does for text.
  - Locale texts that state amounts (`filing.yml:79`, `models.yml:131`, the asset hints) take them as `%{variables}`.
  - `Revenue`, `Expense` and the calculator use one helper for 10/110.
- **Tests.** One test per year asserts the year's headline figures, with the source URL in a comment, like the existing service tests. Another test fails once `Date.current.year` is past the table's last 年分, so the yearly update can't be forgotten.
- **Model changes the rules need, kept small.**
  - A 55万 / 75万 `filing_type`.
  - On the year's 設定 form: a 消費税 status (免税 / 2割・3割特例 eligible / 簡易課税 with 事業区分 / 本則), instead of always picking the cheapest.
  - 合計所得金額 passed into the 基礎控除 lookup. There is no circularity: it is computed before 所得控除.

## 4. What was fixed (branch `feat/year-aware-tax-rules`)

Every value below now lives in `TaxRules` (`app/models/tax_rules.rb`), keyed by year as in section 3, and is taken from the tables above. The figures are for the typical user of section 2 (¥5,000,000 sales, ¥1,000,000 expenses, 青色 with e-Tax, no salary), from the tests that hold them.

| Fix | Before | After | Test |
|---|---|---|---|
| 基礎控除 by 合計所得金額 and year | 48万 every year | 2025: 95万…58万 tiers; 2026–2027: 104万 / 67万 / 62万 tiers. 所得税 2026: ¥184,188 → ¥127,012 (−¥57,176); 2025: → ¥143,348 | `income_tax_calculator_test.rb`, `tax_rules_test.rb` |
| 給与所得控除 by year | 令和2〜6年分 table | min 65万 to 190万 (2025), 74万 to 220万 (2026–2027). At ¥1,625,000 of salary: ¥550,000 → ¥740,000. 住民税 and 国保 use the same 給与所得 (their minimum matches a 年度 later) | `salary_income_test.rb` |
| 青色申告特別控除 from the settings | 65万 / 10万 / 0 | 青色・記帳方式・提出方法 → 65万 / 55万 / 10万 (to 2026), 65万 / 10万 (2027: paper 10万). A paper filer with 複式簿記: 65万 → 55万. The 75万 tier from 2027 isn't offered | `income_tax_calculator_test.rb`, `split_filing_type_migration_test.rb` |
| 消費税 method chosen per year | cheapest of three, every year | 免税 / 本則 / 簡易 (事業区分 1–6) / 2割 (to 2026) / 3割 (2027–2028); unset → cheapest allowed, with a notice; 免税 posts nothing | `consumption_tax_calculator_test.rb`, `fiscal_years_controller_test.rb` |
| 経過措置 in 本則課税 | 0% | 80% to 2026-09-30, 70% / 50% / 30% after, by purchase date. Example: ¥90,000 → ¥75,000 | `consumption_tax_calculator_test.rb` |
| 簡易課税 みなし仕入率 | 50% always | by 事業区分 (90–40%) | same |
| 国保 (特別区) | mix of 令和6・7年度, 介護 2.29% | 令和7年度 and 令和8年度 rates and caps, 子ども・子育て支援金分 from 令和8年度. 2025 income at ¥3,350,000: ¥367,780 → ¥376,009 | `health_insurance_estimator_test.rb` |
| iDeCo limit | ¥816,000 | ¥823,000 (2026), ¥900,000 (2027); the note states the year's limit | `tax_saving_simulator_test.rb` |
| 確定申告 deadlines | 3/15 and 3/31 fixed | moved to the Monday on a weekend (2026-03-16 for 令和7年分) | `tax_rules_test.rb`, `fiscal_year_test.rb` |
| Surtax label | 復興特別所得税 (2.1%) | from 2027: 復興特別所得税 (1.1%) + 防衛特別所得税 (1%), still 2.1% in all | `filing_in_english_test.rb` |
| Estimated years | — | a year outside a table uses the nearest year's rules and says so (`EstimatedRulesNotice`); 2026's 住民税 and 国保 (令和9年度) are estimated until published | `tax_reserve_estimator_test.rb`, `fiscal_years_controller_test.rb` |
| Duplicates | 480,000 in the deductions view; 10.21% / 20.42% / ¥1,000,000 and the tax rates in `document_form_controller.js`; rates in locale texts | the deductions page shows the calculator's 基礎控除; the script gets the rates from the page; the 源泉徴収 hint, 住民税 note, marginal-rate note, iDeCo note and surtax label interpolate TaxRules' values | `filing_in_english_test.rb`, `document_form_test.rb` (Chrome) |

Not changed, as section 2 and the task scoped them out: 8% sales, mixed-rate receipts, 所得金額調整控除, ふるさと納税 and 生命保険料 caps, the 住民税 edge cases (調整控除 below 5万, 非課税 line, tiers above 2,400万), eligibility checks for the 2割 / 3割特例 and 簡易課税, the ¥1億 経過措置 cap, corporations. The asset thresholds written in locale texts (10万 / 20万 / 30万・40万 / 300万) are left as text: they don't change by year, and the 少額特例's date switch is described there in words.

Still to fill in when published: 令和9年度's 住民税 基礎控除 and 特別区 国保 rates (the 令和9年度税制改正大綱 and 特別区, early 2027), and the 2028 entry (基礎控除 99万 / 62万, 給与所得控除 min 69万, whose band edge is unsure).
