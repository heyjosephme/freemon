# frozen_string_literal: true

# 既定: of a book's addresses, and of its bank accounts, exactly one is the
# default while there are any. The first one made is it; making another the
# default takes it from the one that was; deleting the default hands it to the
# oldest that is left. It can't simply be given up: that would leave none.
#
# The table has `book_id`, `is_default` and a unique index on book_id where
# is_default, so two defaults can't be stored even by mistake.
module DefaultInBook
  extend ActiveSupport::Concern

  included do
    scope :default_first, -> { order(is_default: :desc, id: :asc) }

    before_validation :keep_a_default
    before_save :take_default_from_the_others, if: -> { is_default? && (new_record? || is_default_changed?) }
    after_destroy :pass_default_on, if: :is_default?
  end

  class_methods do
    # On a book's own: book.bank_accounts.default
    def default = find_by(is_default: true)
  end

  def make_default! = update!(is_default: true)

  private

  # The same book's others.
  def others = self.class.where(book_id: book_id).where.not(id: id)

  # The first is the default whatever was asked, and the default stays it
  # until another takes over.
  def keep_a_default
    self.is_default = true if new_record? ? others.none? : is_default_in_database
  end

  # Before this one is written, so the index never sees two.
  def take_default_from_the_others
    others.where(is_default: true).update_all(is_default: false)
  end

  def pass_default_on
    others.order(:id).first&.update_columns(is_default: true)
  end
end
