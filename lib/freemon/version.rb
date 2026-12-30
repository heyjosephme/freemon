# frozen_string_literal: true

module Freemon
  # Which Freemon an instance is running, for the history (LedgerHistory notes
  # it on every version, since an update can change what a save posts): the
  # commit, from FREEMON_VERSION when whoever built the image set it, else
  # from the checkout's .git folder, read as files so that no git command is
  # needed. An instance with neither (the Docker image) has none, and records
  # it as empty.
  module Version
    class << self
      def current
        return @current if defined?(@current)

        @current = read(Rails.root)
      end

      def read(root)
        ENV["FREEMON_VERSION"].presence || git_head(Pathname(root).join(".git"))
      end

      private

      def git_head(git)
        head = File.read(git.join("HEAD")).strip
        return head.presence unless head.start_with?("ref: ")

        ref = head.delete_prefix("ref: ")
        loose = git.join(ref)
        return File.read(loose).strip.presence if loose.file?

        File.foreach(git.join("packed-refs")) { |line| return line.split.first if line.strip.end_with?(" #{ref}") }
        nil
      rescue SystemCallError
        nil
      end
    end
  end
end
