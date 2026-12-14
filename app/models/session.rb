# frozen_string_literal: true

# One signed-in browser. It is a row rather than a signed blob so that it can
# be listed and ended from the server (a password reset ends them all); the
# browser only holds its id, in a signed cookie. Nothing here knows about
# cookies: Authentication#find_session is the one place that turns a request
# into a Session, which is where a bearer token for a mobile client would be
# looked up too.
class Session < ApplicationRecord
  belongs_to :user
  # The book this browser is looking at; nil means the user's first.
  belongs_to :book, optional: true
end
