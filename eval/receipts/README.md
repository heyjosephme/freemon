# Receipts for the extraction eval

Real receipts go in this folder. Everything in it except this file and
`ground_truth.example.csv` is ignored by git, and so are the saved runs in
`eval/runs/`. Running the eval sends each file to the model provider
(Anthropic), so only put receipts here that you're willing to send.

## Layout

```
eval/receipts/
  ground_truth.csv     your labels (copy ground_truth.example.csv to start)
  IMG_0412.HEIC        photos and PDFs, any names: JPEG, PNG, WebP, HEIC or PDF
  taxi.jpg
  ...
```

## ground_truth.csv

One row per receipt, with the header row from the example:

| column | what to write |
|---|---|
| `file` | the file's name in this folder |
| `date` | `2026-12-03` (or `2026/12/3`) |
| `total` | the tax-inclusive total in yen: `3520`, or `"¥3,520"` in quotes |
| `vendor` | the shop's name. A short form is enough: `ローソン` matches `株式会社ローソン 渋谷店` |
| `registration_number` | the インボイス登録番号, `T1234567890123` |
| `category` | the category you'd file it under: `交通費`, `書籍`, `ソフトウェア`, … (any name the expense CSV import accepts) |
| `amount_10`, `amount_8` | the tax-inclusive amount at each rate |

Two things a cell can say besides a value:

- **Blank** means "not labelled". The field isn't scored for that receipt.
- **`-`** means "this must come back empty": no 登録番号 on the receipt, no 8% items, and so on. A value there counts as a miss.

A photo or PDF holding two receipts gets two rows with the same `file`, in
reading order. Files with no row are still run (you see what they cost and
whether they were rejected) but not scored.

## Running it

```bash
export FREEMON_ANTHROPIC_API_KEY=sk-ant-...      # this shell only; never in the repo
bin/rails receipts:eval                           # eval/receipts with the default model
bin/rails receipts:eval MODEL=claude-haiku-5-5    # another model
bin/rails receipts:compare A=eval/runs/<one>.json B=eval/runs/<other>.json
```

Each run prints its report and saves everything, raw responses included, to
`eval/runs/<time>-<model>.json`. After changing a stage 3 rule, re-score a
saved run without calling the model again:

```bash
bin/rails receipts:eval REPLAY=eval/runs/<run>.json
```

The eval never touches the database.
