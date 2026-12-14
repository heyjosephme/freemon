# frozen_string_literal: true

module ReceiptExtraction
  # The prompt and the strict output schema for stage 2. Bump PROMPT_VERSION
  # whenever either changes: it's stored with every scan and eval run, so
  # results from different prompts aren't compared by accident.
  module Schema
    PROMPT_VERSION = "2026-12-13.1"

    IMAGE_TYPES = %w[receipt invoice not_a_receipt unreadable].freeze
    TAX_RATES = %w[10 8 none].freeze
    PAYMENT_METHODS = %w[cash credit_card e_money qr_code bank_transfer other].freeze

    PROMPT = <<~TEXT
      You read Japanese receipts (領収書, レシート) and invoices (請求書) for a freelancer's bookkeeping app. The file is a photo or PDF. Transcribe what is printed on it into the output schema.

      Your output pre-fills an expense entry, and deterministic code then cross-checks every field you return. A person reviews only the fields that are flagged or empty. So an empty field costs them a few seconds, while a wrong value that looks right can end up in a tax return. Never guess: when something is not printed, is cut off, or you cannot read it with confidence, return null for that field. A wrong amount is worse than a missing one. Do not compute, infer or repair values to make the numbers consistent; report what is printed, even when it does not add up.

      image_type:
      - "receipt": a 領収書 or レシート, including card slips and e-receipts.
      - "invoice": a 請求書 or 納品書 that asks for payment.
      - "not_a_receipt": anything else. Return an empty receipts array.
      - "unreadable": it may be a receipt, but too little can be read to extract anything. Return an empty receipts array.

      receipts: one entry per separate receipt or invoice visible in the file, in reading order. Normally there is exactly one.

      For each receipt:
      - date_text: the transaction date exactly as printed, for example "令和8年12月3日" or "2026/12/03". date: the same date as YYYY-MM-DD. Use the date of the purchase, not a print time, a due date or a card settlement date.
      - vendor_name: the shop or company that issued it, as printed (include the branch name if it is part of the printed name).
      - registration_number: the インボイス登録番号 exactly as printed (T followed by 13 digits). null when none is printed. Do not use a phone number or a 法人番号 that has no T.
      - total_text: the grand total exactly as printed, for example "¥3,520". total: the same amount as an integer number of yen, tax included. This is the amount charged (合計), not the cash handed over (お預り) and not the change (お釣り).
      - tax_lines: one entry for each tax rate the receipt itemises: "10", "8" (軽減税率) or "none" (非課税, 不課税, 対象外). amount is the tax-inclusive amount subject to that rate (税込の対象額); tax is the 消費税 printed for that rate. If the receipt prints only a tax-exclusive figure for a rate, return null for amount and do not add the tax on yourself. If it prints no breakdown by rate at all, return an empty array.
      - payment_method: how it was paid, when the receipt says so; otherwise null.
      - description: what was bought, in a few words of Japanese suitable as a bookkeeping entry's description, for example "コピー用紙・文房具" or "タクシー代". Take it from the items or the 但し書き. null if the receipt does not say.

      suggestion is different from everything above: it is your guess, clearly separated from the transcribed facts, and the user will treat it as a guess. Pick the bookkeeping category that most likely fits and give the reason in one short Japanese sentence:
      - equipment: 備品・器具 (hardware, furniture, tools)
      - office: 家賃・事務所 (rent, coworking space)
      - utilities: 水道光熱費
      - entertainment: 接待交際費 (meals with clients, gifts)
      - communication: 通信費 (phone, internet, postage)
      - software: ソフトウェア・サブスクリプション
      - transportation: 交通費 (train, taxi, parking, fuel)
      - books: 書籍・学習
      - other: anything else, or when it is unclear
    TEXT

    USER_TEXT = "この画像（またはPDF）を読み取ってください。"

    nullable = ->(type, description) { { type: [ type, "null" ], description: description } }

    # Every property is required and "couldn't read it" is null, which keeps
    # the schema inside the API's limits for strict output (no optional
    # properties; ten nullable ones against a limit of sixteen).
    JSON_SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: %w[image_type receipts],
      properties: {
        image_type: { type: "string", enum: IMAGE_TYPES },
        receipts: {
          type: "array",
          items: {
            type: "object",
            additionalProperties: false,
            required: %w[date_text date vendor_name registration_number total_text total tax_lines payment_method description suggestion],
            properties: {
              date_text: nullable.("string", "The date exactly as printed"),
              date: nullable.("string", "The same date as YYYY-MM-DD"),
              vendor_name: nullable.("string", "Issuer's name as printed"),
              registration_number: nullable.("string", "インボイス登録番号 as printed"),
              total_text: nullable.("string", "The total exactly as printed"),
              total: nullable.("integer", "The total in yen, tax included"),
              tax_lines: {
                type: "array",
                items: {
                  type: "object",
                  additionalProperties: false,
                  required: %w[rate amount tax],
                  properties: {
                    rate: { type: "string", enum: TAX_RATES },
                    amount: nullable.("integer", "Tax-inclusive amount subject to this rate, in yen"),
                    tax: nullable.("integer", "消費税 printed for this rate, in yen")
                  }
                }
              },
              payment_method: { anyOf: [ { type: "string", enum: PAYMENT_METHODS }, { type: "null" } ] },
              description: nullable.("string", "What was bought, a few words of Japanese"),
              suggestion: {
                type: "object",
                description: "A guess, kept apart from the transcribed facts",
                additionalProperties: false,
                required: %w[category reason],
                properties: {
                  category: { type: "string", enum: Expense.categories.keys },
                  reason: { type: "string", description: "One short Japanese sentence" }
                }
              }
            }
          }
        }
      }
    }.freeze
  end
end
