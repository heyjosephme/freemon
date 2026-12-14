# frozen_string_literal: true

# Lists a record's saved attachments inside its form as checked checkboxes.
# Assigning to a has_many_attached replaces the whole collection, so every file
# to keep must be resubmitted by signed_id; unchecking one removes it on save.
# The controller takes back only the signed ids of this record's own files
# (ServesStoredFiles#own_files). Each name opens the file through `file_path`,
# the app's own route for it.
class Components::AttachedFiles < Components::Base
  def initialize(attachments:, field_name:, file_path:)
    # Uploads from a failed submission were never saved and have no signed_id yet.
    @attachments = attachments.select { |attachment| attachment.persisted? && attachment.blob.persisted? }
    @field_name = field_name
    @file_path = file_path
  end

  def view_template
    return if @attachments.empty?

    div(class: "mb-4") do
      p(class: "text-sm font-medium text-ink mb-2") { "添付済みファイル:" }
      @attachments.each do |attachment|
        label(class: "flex items-center gap-2 text-sm text-muted mb-1") do
          input(type: "checkbox", name: @field_name, value: attachment.signed_id, checked: true,
                class: CHECKBOX)
          a(href: @file_path.call(attachment), target: "_blank", rel: "noopener", class: LINK) { attachment.filename.to_s }
          span(class: "text-subtle") { "(#{ActiveSupport::NumberHelper.number_to_human_size(attachment.byte_size)})" }
        end
      end
      p(class: "mt-1 text-sm text-muted") { "チェックを外して保存すると削除されます。" }
    end
  end
end
