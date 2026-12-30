# frozen_string_literal: true

# 使い方と書類: the documents kept beside the books (Freemon::Manual), read
# and printed here. They show nothing of anyone's records, and the app serves
# them itself: no page of them asks anything of the internet.
class ManualsController < ApplicationController
  def index
    render Views::Manuals::Index.new(documents: Freemon::Manual.all)
  end

  def show
    document = Freemon::Manual.find(params[:id]) or raise ActiveRecord::RecordNotFound
    render Views::Manuals::Show.new(document: document, mode: Freemon::Mode.personal? ? "personal" : "hosted")
  end
end
