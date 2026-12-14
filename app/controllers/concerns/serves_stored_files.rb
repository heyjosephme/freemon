# frozen_string_literal: true

# Sends an uploaded file to the person looking at the record it is attached
# to. The controller finds that record through Current.book first, so the file
# is as private as the record: there is no URL that works for anyone else, or
# without signing in, and nothing a copied link could carry.
#
# What a browser may show in place is Active Storage's own list (PDFs and
# images); anything else, HTML and SVG included, is sent as a download with a
# harmless content type, so an uploaded file can never run as a page of this
# site.
module ServesStoredFiles
  extend ActiveSupport::Concern

  private

  def send_stored_file(attachment)
    blob = attachment.blob
    send_private_data blob.download, filename: blob.filename.to_s, type: blob.content_type_for_serving,
                                     disposition: blob.forced_disposition_for_serving || "inline"
  end

  # Not kept by the browser or anything between it and the app.
  def send_private_data(data, **options)
    no_store
    send_data data, **options
  end

  # The files a form may keep on a record: new uploads, and of the signed ids
  # it sends back (Components::AttachedFiles) only those of files already on
  # that record. Somebody else's signed id, if one ever leaked, attaches nothing.
  def own_files(submitted, attachments)
    kept = attachments.map(&:blob_id)
    Array(submitted).select do |file|
      next file.present? unless file.is_a?(String)

      blob = file.present? && ActiveStorage::Blob.find_signed(file)
      blob && kept.include?(blob.id)
    end
  end
end
