# frozen_string_literal: true

World(Abgleich::Assertions)
World(Abgleich::WebhookAssertions)
World(Abgleich::ReviewContext)

RSpec.configure do |config|
  config.wait_delay = 0.02
  config.wait_timeout = 6
end
