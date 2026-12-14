# frozen_string_literal: true

# A hosted or personal instance starts empty: people sign up, or bin/freemon
# makes its owner, and each new book brings its own chart of accounts
# (ChartOfAccounts). Only the public demo and development are seeded.

if Freemon::Demo.enabled?
  Freemon::Demo.seed if Book.none?
elsif Rails.env.development?
  # Development asks for a sign-in like a hosted instance does. This is who to sign in as.
  developer = User.find_by(email_address: Freemon::Development::EMAIL) || Freemon::Development.adopt_or_create_user
  Freemon::Demo.seed_sample_data(developer.books.create!(name: Freemon::Demo::BOOK_NAME)) if developer.books.none?
  puts "Sign in as #{Freemon::Development::EMAIL} / #{Freemon::Development::PASSWORD}"
end
