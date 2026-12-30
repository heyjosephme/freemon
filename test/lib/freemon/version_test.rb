# frozen_string_literal: true

require "test_helper"

# Which Freemon is running, for the history. It never needs git, and an
# instance that can't tell records none.
class Freemon::VersionTest < ActiveSupport::TestCase
  COMMIT = "0123456789abcdef0123456789abcdef01234567"

  setup { @given, ENV["FREEMON_VERSION"] = ENV["FREEMON_VERSION"], nil }
  teardown do
    ENV["FREEMON_VERSION"] = @given
    Freemon::Version.remove_instance_variable(:@current) if Freemon::Version.instance_variable_defined?(:@current)
  end

  test "without a .git folder there is no version" do
    Dir.mktmpdir { |root| assert_nil Freemon::Version.read(root) }
  end

  test "the commit is read from the checkout's files: a branch, a packed branch, a detached head" do
    checkout(HEAD: "ref: refs/heads/main\n", "refs/heads/main": "#{COMMIT}\n") { |root| assert_equal COMMIT, Freemon::Version.read(root) }
    checkout(HEAD: "ref: refs/heads/main\n", "packed-refs": "# pack-refs with: peeled\n#{"f" * 40} refs/heads/other\n#{COMMIT} refs/heads/main\n") do |root|
      assert_equal COMMIT, Freemon::Version.read(root)
    end
    checkout(HEAD: "#{COMMIT}\n") { |root| assert_equal COMMIT, Freemon::Version.read(root) }
    checkout(HEAD: "ref: refs/heads/gone\n") { |root| assert_nil Freemon::Version.read(root) }
  end

  test "FREEMON_VERSION, when whoever built the instance set it, comes first" do
    ENV["FREEMON_VERSION"] = "2028.1"

    checkout(HEAD: "#{COMMIT}\n") { |root| assert_equal "2028.1", Freemon::Version.read(root) }
  end

  test "an image built without the FREEMON_VERSION argument has it empty, which is none" do
    assert_includes Rails.root.join("Dockerfile").read, %(ARG FREEMON_VERSION=""\nENV FREEMON_VERSION="${FREEMON_VERSION}")
    ENV["FREEMON_VERSION"] = ""

    Dir.mktmpdir { |root| assert_nil Freemon::Version.read(root) }
  end

  test "an instance with no version records its history all the same, with none" do
    Freemon::Version.instance_variable_set(:@current, nil)

    book.fiscal_years.create!(year: 2028).expenses.create!(description: "設備", amount: 10_000, date: Date.new(2028, 1, 31))

    assert_equal [ "created", nil ], book.ledger_versions.of_entries.sole.then { |version| [ version.event, version.app_version ] }
  end

  test "here it is this checkout's commit" do
    assert_match(/\A\h{40}\z/, Freemon::Version.read(Rails.root)) if Rails.root.join(".git").directory?
  end

  private

  def checkout(files)
    Dir.mktmpdir do |root|
      files.each do |name, text|
        path = File.join(root, ".git", name.to_s)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, text)
      end
      yield root
    end
  end
end
