# frozen_string_literal: true

Given('GitHub consistently takes too long to list pull requests in repository {string}') do |repository|
  Abgleich.github.fail_repository(repository, 'timeout')
end

Given("either repository's pull requests can be listed within a sweep but both lists exceed the deadline") do
  Abgleich.github.fail_with('slow list')
end

Then('the first {string} sweep should time out in repository {string}') do |sweep, repository|
  job = { 'auto-merge' => 'automerge', 'cleanup' => 'cleanup' }.fetch(sweep)
  wait_for { Abgleich.job_logs(job).first }.to include(
    'trigger' => 'schedule', 'level' => 'error',
    'error' => a_string_including("#{job}: repository #{repository}", 'github: list pull requests', 'context deadline exceeded')
  )
end

Then('a later {string} sweep should time out again in repository {string}') do |sweep, repository|
  job = { 'auto-merge' => 'automerge', 'cleanup' => 'cleanup' }.fetch(sweep)
  wait_for do
    Abgleich.job_logs(job).count do |check|
      check['trigger'] == 'schedule' && check['level'] == 'error' &&
        check.fetch('error').include?("#{job}: repository #{repository}") && check.fetch('error').include?('context deadline exceeded')
    end
  end.to be >= 2, "expected #{sweep} to revisit #{repository} while GitHub remained slow"
end
