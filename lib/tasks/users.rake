# frozen_string_literal: true

namespace :users do
  desc "Add a user and their first book, for an instance with sign-up closed. " \
       "Usage: bin/rails users:create EMAIL=taro@example.com (asks for the password; or PASSWORD=...)"
  task create: :environment do
    email = ENV["EMAIL"].presence or abort "Usage: bin/rails users:create EMAIL=taro@example.com"
    password = ENV["PASSWORD"].presence || begin
      require "io/console"
      $stdin.tty? or abort "Give the password as PASSWORD=... when not at a terminal."
      $stdin.getpass("Password for #{email} (#{User::PASSWORD_LENGTH.min} characters or more): ")
    end

    user = User.register({ email_address: email, password: password })
    abort "Not created: #{user.errors.map(&:message).join("、")}" unless user.persisted?

    puts "Created #{user.email_address} with the book 「#{user.books.sole.name}」."
  end
end
