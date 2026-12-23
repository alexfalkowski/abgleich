# frozen_string_literal: true

Given('GitHub event checks are configured between hourly sweeps') do
  Abgleich.use_config('events_hourly')
end

Given('the worker restarted with the current configuration') do
  completed = Abgleich.job_logs('automerge').length
  Abgleich.restart
  wait_for { Abgleich.job_logs('automerge').length }.to be > completed, 'expected the restarted worker to finish its startup sweep'
  expect_successful_check('automerge')
end

Given('the repository notification uses uppercase names') do
  @repository_event = Abgleich.github.repository_notification
  repository = @repository_event[:repository]
  repository[:owner][:login].upcase!
  repository[:name].upcase!
  repository[:full_name].upcase!
end

Given('the event repository is now {string}') do |condition|
  repository = Abgleich::GitHubRepository::DEFAULT_REPOSITORY
  case condition
  when 'on hold' then Abgleich.github.label_pull('feature', 'hold')
  when 'opted out' then Abgleich.github.add_repository(repository, auto_merge: false)
  when 'archived' then Abgleich.github.add_repository(repository, archived: true)
  when 'disabled' then Abgleich.github.add_repository(repository, disabled: true)
  when 'no longer installed' then Abgleich.github.clear_repositories
  when 'suspended' then Abgleich.github.fail_with('suspended installation')
  end
end

Given('a scheduled sweep is waiting for its repository snapshot') do
  scans = Abgleich.github.progress.fetch(:scans)
  Abgleich.restart { Abgleich.github.pause_pull_listing }
  wait_for { Abgleich.github.progress.fetch(:scans) }.to be > scans, 'expected the startup sweep to be waiting for GitHub'
end

Given('an event check is waiting for its repository snapshot') do
  scans = Abgleich.github.progress.fetch(:scans)
  Abgleich.github.pause_pull_listing
  @event_response = Abgleich.deliver_event('push', Abgleich.github.repository_notification)
  wait_for { Abgleich.github.progress.fetch(:scans) }.to be > scans, 'expected the event check to be waiting for GitHub'
end

Given('event checks and sweeps are both enabled on the regular schedule') do
  completed = Abgleich.job_logs('automerge').length
  Abgleich.restart { Abgleich.use_config('events_regular') }
  wait_for { Abgleich.job_logs('automerge').length }.to be > completed, 'expected the regular schedule to finish its startup sweep'
  expect_successful_check('automerge')
end

Given('the event check for branch {string} failed') do |branch|
  completed = Abgleich.job_logs('automerge').length
  Abgleich.restart { Abgleich.use_config('events_regular') }
  wait_for { Abgleich.job_logs('automerge').length }.to be > completed, 'expected the regular schedule to finish its startup sweep'
  expect_successful_check('automerge')

  Abgleich.github.add_pull(branch)
  Abgleich.github.fail_with('list')
  @event_response = Abgleich.deliver_event('push', Abgleich.github.repository_notification)
  wait_for { Abgleich.logs }.to include(a_hash_including('msg' => 'automerge event finished', 'level' => 'error'))
end

Given('an event check for branch {string} is waiting for GitHub') do |branch|
  Abgleich.github.add_pull(branch)
  Abgleich.github.fail_with('timeout')
  scans = Abgleich.github.progress.fetch(:scans)
  @event_response = Abgleich.deliver_event('push', Abgleich.github.repository_notification)
  wait_for { Abgleich.github.progress.fetch(:scans) }.to be > scans, 'expected an active event check before restarting'
  Abgleich.github.fail_with(nil)
end

Given('the event check for branch {string} timed out') do |branch|
  Abgleich.github.add_pull(branch)
  Abgleich.github.fail_with('timeout')
  Abgleich.deliver_event('push', Abgleich.github.repository_notification)
  wait_for { Abgleich.logs }.to include(
    a_hash_including('msg' => 'automerge event finished', 'level' => 'error', 'error' => a_string_including('context deadline exceeded'))
  )
  expect_healthy_worker
end

When('GitHub delivers a {string} notification with action {string}') do |kind, action|
  @event_response = Abgleich.deliver_repository_notification(kind, action)
end

When('GitHub delivers the repository notification') do
  @event_response = Abgleich.deliver_event('push', @repository_event)
end

When('GitHub delivers these notifications') do |table|
  @notification_deliveries = table.hashes.map do |row|
    kind = row.fetch('event')
    action = row.fetch('action')
    response = Abgleich.deliver_repository_notification(kind, action)
    ["#{kind} #{action}".strip, Integer(row.fetch('status')), response.code]
  end
end

When('GitHub delivers repository notifications with these problems') do |table|
  @notification_deliveries = table.hashes.map do |row|
    problem = row.fetch('problem')
    event = Abgleich.github.repository_notification
    signature = nil
    case problem
    when 'an invalid signature' then signature = 'sha256=invalid'
    when 'a missing signature' then signature = ''
    when 'another installation' then event[:installation][:id] += 1
    when 'no installation' then event.delete(:installation)
    when 'another owner' then event[:repository][:owner][:login] = 'someone'
    when 'no repository' then event.delete(:repository)
    when 'inconsistent repository' then event[:repository][:full_name] = 'alexfalkowski/other'
    when 'an invalid JSON body' then event = '{'
    else raise ArgumentError, "unknown repository notification problem: #{problem}"
    end

    response = Abgleich.deliver_event('push', event, signature:)
    [problem, Integer(row.fetch('status')), response.code]
  end
end

When('GitHub delivers repeated notifications before the sweep finishes') do
  requests = Array.new(5) { Thread.new { Abgleich.deliver_event('push', Abgleich.github.repository_notification) } }
  @event_responses = requests.map(&:value)
  Abgleich.github.resume_pull_listing
end

When('a new branch {string} and repeated notifications arrive during the check') do |branch|
  Abgleich.github.add_pull(branch)
  requests = Array.new(5) { Thread.new { Abgleich.deliver_event('push', Abgleich.github.repository_notification) } }
  @event_responses = requests.map(&:value)
  Abgleich.github.resume_pull_listing
end

When('notifications for {int} distinct repositories and duplicates arrive before the sweep finishes') do |count|
  events = Array.new(count) do |index|
    Abgleich.github.repository_notification(repository: "alexfalkowski/queued-#{index}")
  end
  events.push(events.first, events.last)
  @event_responses = events.map { |event| Abgleich.deliver_event('push', event) }
  Abgleich.github.resume_pull_listing
end

When('the worker resumes its regular schedule after GitHub recovers') do
  Abgleich.github.fail_with(nil)
end

When('GitHub recovers and sends another repository notification') do
  Abgleich.github.fail_with(nil)
  @event_response = Abgleich.deliver_event('push', Abgleich.github.repository_notification)
end

Then('the event delivery should return HTTP {int}') do |status|
  expect(@event_response.code).to eq(status), "expected event delivery HTTP #{status}, got #{@event_response.code}"
end

Then('every repository notification should return HTTP 204') do
  expect(@event_responses.map(&:code)).to all(eq(204)), 'expected every notification to be queued without waiting for GitHub'
end

Then('each notification should return the expected HTTP status') do
  @notification_deliveries.each do |description, expected_status, status|
    expect(status).to eq(expected_status), "expected HTTP #{expected_status} for #{description.inspect} notification, got #{status}"
  end
end

Then('exactly {int} event check(s) should finish') do |count|
  @expected_event_checks = count
  wait_for { Abgleich.logs.count { |record| record['msg'] == 'automerge event finished' } }.to eq(count)
end

Then('no extra event checks should follow') do
  expect_event_barrier
  completed = Abgleich.logs.count { |record| record['msg'] == 'automerge event finished' }
  expect(completed).to eq(@expected_event_checks + 1), 'expected duplicates to combine before the later control notification'
end

Then('no further scheduled sweep should have completed') do
  expect(Abgleich.job_logs('automerge').length).to eq(1), 'expected the webhook to act before the next hourly sweep'
end

Then('the notifications should cause no repository check') do
  expect_event_barrier
  expect(Abgleich.github.progress.fetch(:scans)).to eq(2), 'expected only the startup sweep and the later control notification to run'
  expect_no_automation_mutations
end

Then('branch {string} should await its next scheduled sweep') do |branch|
  expect(Abgleich.github.rebased?(branch)).to be(false), "expected #{branch} to remain untouched by another repository's notification"
end

Then('no event mutations should reach GitHub') do
  expect_no_automation_mutations
end

Then('the event check should fail') do
  wait_for { Abgleich.logs }.to include(a_hash_including('msg' => 'automerge event finished', 'level' => 'error'))
  expect_healthy_worker
end

Then('the sweep and failed event check should each summarize their GitHub calls') do
  logs = Abgleich.logs
  checks = logs.select { |record| ['job finished', 'automerge event finished'].include?(record['msg']) }
  expect(checks).to contain_exactly(
    a_hash_including('msg' => 'job finished', 'job' => 'automerge', 'trigger' => 'schedule',
                     'http' => { 'calls' => a_value > 1, 'duration' => a_kind_of(String) }),
    a_hash_including('msg' => 'automerge event finished', 'level' => 'error',
                     'http' => a_hash_including('calls' => a_value > 1, 'duration' => a_kind_of(String), 'errors' => 1))
  )
  expect(logs).not_to include(a_hash_including('system' => 'http', 'url.path' => a_string_starting_with('/github/')))
end

Then('GitHub should receive a separate trace for each check') do
  sweep = Abgleich.job_logs('automerge').first
  event = Abgleich.logs.find { |record| record['msg'] == 'automerge event finished' }
  traces = [sweep, event].map { |record| record.fetch('trace_id') }
  expect(traces.uniq.size).to eq(2), 'expected independent traces for the scheduled sweep and event check'
  expect(Abgleich.github.trace_ids).to match_array(traces)
end

Then('event and scheduled checks should not overlap') do
  expect(Abgleich::GitHubService.request_counts.fetch(:peak_scans)).to eq(1), 'expected event checks and sweeps to share execution'
end

Then('the interrupted event check should be cancelled') do
  expect(Abgleich.logs).to include(
    a_hash_including('msg' => 'automerge event finished', 'level' => 'error', 'error' => a_string_including('context canceled'))
  )
end
