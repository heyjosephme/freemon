# frozen_string_literal: true

# データのダウンロード: a year's records as one ZIP (YearExport). The page is a
# GET and starts nothing; the ZIP is built by its button, a POST, so a link
# Turbo prefetches on hover can't build one.
class ExportsController < ApplicationController
  # Building reads every file of the year, so it is limited in every mode.
  rate_limit to: 5, within: 1.minute, only: :create, name: "export", store: Freemon::RateLimit

  before_action :set_fiscal_year

  def show
    render Views::Exports::Show.new(fiscal_year: @fiscal_year, summary: export.summary, files: stores_files?)
  end

  def create
    zip = export.to_io
    no_store # as private as the files in it
    send_file_headers!(type: "application/zip", disposition: "attachment", filename: export.filename)
    response.headers["Content-Length"] = zip.size.to_s
    self.response_body = ZipBody.new(zip)
  end

  private

  # The ZIP, a piece at a time: it is never read into memory whole. The file
  # has no name on disk any more (YearExport#to_io), so closing it is all the
  # cleaning up there is, and that happens when the sending ends or breaks off.
  class ZipBody
    CHUNK = 64.kilobytes

    def initialize(io)
      @io = io
    end

    def each
      while (chunk = @io.read(CHUNK))
        yield chunk
      end
    ensure
      @io.close
    end
  end

  def set_fiscal_year
    @fiscal_year = Current.book.fiscal_years.find(params[:fiscal_year_id])
  end

  def export = @export ||= YearExport.new(@fiscal_year, files: stores_files?)

  # The demo stores no files, so its ZIP is the CSV lists alone.
  def stores_files? = !Freemon::Demo.enabled?

  # A download, not a write: it doesn't use up the demo's allowance for those.
  def own_rate_limit? = action_name == "create"
end
