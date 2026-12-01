# frozen_string_literal: true

# Nightly in the public demo (config/recurring.yml). Freemon::Demo.reset! raises
# anywhere else, so real books can't be wiped by this job.
class DemoResetJob < ApplicationJob
  def perform = Freemon::Demo.reset!
end
