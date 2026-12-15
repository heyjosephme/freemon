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

    user = User.register({ email_address: email, password: password, verified_at: Time.current }) # the administrator vouches for the address
    abort "Not created: #{user.errors.map(&:message).join("、")}" unless user.persisted?

    puts "Created #{user.email_address} with the book 「#{user.books.sole.name}」."
  end

  desc "Give a user a new random password, printed once, and sign them out everywhere. " \
       "For an instance without mail, where nobody can reset their own. Usage: bin/rails users:reset_password EMAIL=taro@example.com"
  task reset_password: :environment do
    email = ENV["EMAIL"].presence or abort "Usage: bin/rails users:reset_password EMAIL=taro@example.com"
    user = User.find_by(email_address: email.strip.downcase) or abort "No user has the address #{email}."

    password = SecureRandom.base58(24)
    User.transaction do
      user.update!(password: password)
      user.sessions.destroy_all
    end

    puts "New password for #{user.email_address}: #{password}"
    puts "It is not shown again. Their browsers have been signed out."
  end
end
