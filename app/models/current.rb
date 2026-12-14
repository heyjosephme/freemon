# frozen_string_literal: true

# Who is making this request, and which of their books they are looking at.
# Set by the Authentication concern and read by controllers only: models,
# services, jobs and rake tasks take the book from the records they are given
# (`expense.book`), never from here.
class Current < ActiveSupport::CurrentAttributes
  attribute :session, :user, :book
end
