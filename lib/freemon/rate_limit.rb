# frozen_string_literal: true

module Freemon
  # Where the controllers' rate limits count: Rails.cache. Passed to rate_limit
  # as `store:`, which only ever calls #increment. Test's cache is a null_store
  # that counts nothing, so a test of a limit puts a real store in for its
  # duration with Freemon::RateLimit.counting_in.
  module RateLimit
    class << self
      def increment(...) = (@store || Rails.cache).increment(...)

      def counting_in(store)
        previous, @store = @store, store
        yield
      ensure
        @store = previous
      end
    end
  end
end
