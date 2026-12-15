# frozen_string_literal: true

# design-tokens/tokens.json is where a design token is written. Tailwind reads
# the stylesheet generated from it, which is committed, so after changing the
# JSON:
#
#   bin/rails tokens:build
namespace :tokens do
  desc "Write app/assets/tailwind/tokens.css from design-tokens/tokens.json"
  task build: :environment do
    Freemon::DesignTokens.write!
    puts "wrote #{Freemon::DesignTokens::OUTPUT.delete_prefix("#{Rails.root}/")}"
  end

  desc "Fail if app/assets/tailwind/tokens.css is out of date"
  task check: :environment do
    abort "app/assets/tailwind/tokens.css is out of date: run bin/rails tokens:build" if Freemon::DesignTokens.stale?
    puts "app/assets/tailwind/tokens.css is up to date"
  end
end
