ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

# Receipt extraction is the only code that calls an outside service. Tests use
# stand-in providers; dropping the key makes sure a key exported in the shell
# can't switch the real one on.
ENV.delete("FREEMON_ANTHROPIC_API_KEY")

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Add more helper methods to be used by all tests here...
  end
end
