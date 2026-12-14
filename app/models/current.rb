# frozen_string_literal: true

# Who is making this request. Set by the Authentication concern and read by
# controllers only: models, services, jobs and rake tasks take what they need
# from the records they are given, never from here.
class Current < ActiveSupport::CurrentAttributes
  attribute :session, :user
end
