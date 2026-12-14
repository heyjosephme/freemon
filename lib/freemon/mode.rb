# frozen_string_literal: true

module Freemon
  # The three ways an instance runs, told apart by two environment variables
  # (read once, in config/application.rb):
  #
  #   personal  FREEMON_HOST is set, which only bin/freemon does: one person's
  #             real books on their own machine, with no login screen.
  #   demo      DEMO_MODE without FREEMON_HOST: the public demo, where every
  #             visitor shares one book of sample data.
  #   hosted    neither: people sign in to their own books. It is what an
  #             instance is when nothing says otherwise, so a missing variable
  #             means a login screen, never an open door. Development and test
  #             are hosted too. OPEN_SIGNUP says whether strangers may sign up.
  module Mode
    module_function

    def personal? = Rails.configuration.x.personal == true

    def demo? = !personal? && Rails.configuration.x.demo == true

    def hosted? = !personal? && !demo?

    # Sign-up is a hosted instance's alone: the personal instance has its one
    # owner, and the demo has no accounts at all.
    def open_signup? = hosted? && Rails.configuration.x.open_signup == true

    def name
      if personal? then :personal
      elsif demo? then :demo
      else :hosted
      end
    end
  end
end
