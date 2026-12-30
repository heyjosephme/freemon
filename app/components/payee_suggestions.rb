# frozen_string_literal: true

# The <datalist> behind a 支払先 field (`list: PayeeSuggestions::ID`): the
# payees the given book has used before, and no other book's.
class Components::PayeeSuggestions < Components::Base
  ID = "payee-suggestions"

  def initialize(book:)
    @book = book
  end

  def view_template
    datalist(id: ID) do
      @book.recent_payees.each { |payee| option(value: payee) }
    end
  end
end
