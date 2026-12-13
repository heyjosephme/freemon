# frozen_string_literal: true

# One row per file put through receipt extraction, and one per receipt the
# model found in it (a photo can hold two). Nothing here is ever thrown away:
# the raw response and the check results become evaluation data later.
class CreateReceiptScans < ActiveRecord::Migration[8.1]
  def change
    create_table :receipt_scans do |t|
      t.string :original_filename, null: false
      t.string :content_type
      t.integer :byte_size, null: false
      t.string :sha256, null: false
      t.integer :status, null: false
      t.string :failure_reason
      t.string :image_type
      t.string :provider
      t.string :model
      t.string :effort
      t.string :prompt_version
      t.json :raw_response
      t.integer :input_tokens
      t.integer :output_tokens
      t.integer :duration_ms
      t.string :stop_reason
      t.timestamps

      t.index :sha256
    end

    create_table :receipt_scan_items do |t|
      t.references :receipt_scan, null: false, foreign_key: true
      t.integer :position, null: false
      t.json :extracted, null: false
      t.json :checks, null: false
      # Filled by the review screen (not built yet): what the user finally
      # confirmed, and the Expense it became.
      t.json :confirmed
      t.datetime :confirmed_at
      t.references :expense, foreign_key: { on_delete: :nullify }
      t.timestamps

      t.index [ :receipt_scan_id, :position ], unique: true
    end
  end
end
