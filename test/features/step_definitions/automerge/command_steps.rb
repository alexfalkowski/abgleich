# frozen_string_literal: true

Given('GitHub App comment commands are configured') do
  Abgleich.prepare_github_webhook
end

Given('an earlier command completed before its installation token approached expiry') do
  Abgleich.github.token_lifetime = 61
  Abgleich.github.add_pull('earlier-contribution', auto_merge: false, current: true)
  Nonnative.start
  response = Abgleich.deliver_comment(Abgleich.github.add_comment('earlier-contribution', body: '/ab automerge'))
  expect(response.code).to eq(204), 'expected the earlier App command to complete'
  wait_for { Time.now.utc >= Abgleich.github.token_renews_at }.to be(true), 'expected installation token renewal to become due'
end

Given('comment deliveries are disabled') do
  Abgleich.use_config('server')
end

Given('installation token acquisition exceeds the command deadline') do
  Abgleich.use_config('webhook_short_deadline')
  Abgleich.github.fail_with('installation token timeout')
end

Given('installation token acquisition is still running when a command arrives') do
  Abgleich.use_config('webhook_token_wait')
  Abgleich.github.fail_with('installation token timeout')
  Nonnative.start
  wait_for { Abgleich::GitHubService.request_counts.fetch(:installation_requests) }.to be >= 1, 'expected token acquisition to be running'
end

Given('its comment delivery has {string}') do |problem|
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab automerge')
  case problem
  when 'an invalid signature' then @signature = 'sha256=invalid'
  when 'a missing signature' then @signature = ''
  when 'another installation' then @comment_event[:installation][:id] += 1
  when 'another owner'
    @comment_event[:repository][:owner][:login] = 'someone'
    @comment_event[:repository][:full_name] = 'someone/infraops'
  when 'missing PR identity' then @comment_event[:issue] = nil
  when 'an invalid JSON body' then @comment_event = '{'
  when 'an oversized body' then @comment_event[:comment]['body'] = 'a' * (1024 * 1024)
  end
end

Given('its comment delivery is {string}') do |event|
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab automerge')
  if event == 'an edited comment'
    @comment_event[:action] = 'edited'
  else
    @comment_event[:issue].delete(:pull_request)
  end
end

Given('its original command comment now has {string}') do |change|
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab automerge')
  field, value = {
    'different text' => [:body, 'please wait'],
    'an unknown command' => [:body, '/ab unknown'],
    'extra command text' => [:body, '/ab automerge please'],
    'an edit timestamp' => [:updated_at, '2026-01-01T00:00:06Z'],
    'no edit timestamp' => [:updated_at, nil],
    'no author login' => [:user, { id: 77, login: '', type: 'User' }],
    'a bot author' => [:user, { id: 77, login: 'maintainer', type: 'Bot' }],
    'another pull request' => [:issue_url, 'http://localhost:11001/github/repos/alexfalkowski/infraops/issues/999'],
    'another author' => [:user, { id: 88, login: 'someone', type: 'User' }]
  }.fetch(change)
  Abgleich.github.change_comment(@comment_event.fetch(:comment).fetch('id'), field, value)
end

Given('its command authorization changes before labeling through {string}') do |change|
  Abgleich.github.fail_with("status authorization:#{change}")
end

Given('the comment for branch {string} was created {string} {string}') do |branch, timing, event|
  @comment_event = Abgleich.github.add_comment(branch, body: '/ab automerge')
  Abgleich.github.label_pull(branch, 'bug')
  occurred_at = {
    'before' => '2026-01-01T00:00:06Z',
    'at the same time' => '2026-01-01T00:00:05Z',
    'after' => '2026-01-01T00:00:04Z'
  }.fetch(timing)
  events = { 'the automerge label was removed' => 'UnlabeledEvent', 'auto-merge was disabled' => 'AutoMergeDisabledEvent' }
  Abgleich.github.revoke_comment_request(branch, events.fetch(event), occurred_at:)
end

Given('an earlier comment labeled branch {string} before its label was removed') do |branch|
  Abgleich.github.add_pull(branch, auto_merge: false, current: true)
  @comment_event = Abgleich.github.add_comment(branch, body: '/ab automerge')
  Nonnative.start
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(204)
  Abgleich.github.revoke_comment_request(branch)
  Nonnative.stop
end

When('a maintainer with {string} access comments {string}') do |permission, body|
  @comment_event = Abgleich.github.add_comment('contribution', permission:, body:)
  Nonnative.start unless Nonnative.started?
  @comment_response = Abgleich.deliver_comment(@comment_event)
end

When('a maintainer with {string} access posts these comments') do |permission, table|
  Nonnative.start
  @comment_deliveries = table.hashes.map do |row|
    body = row.fetch('comment')
    event = Abgleich.github.add_comment('contribution', permission:, body:)
    [body, event.fetch(:comment).fetch('id'), Abgleich.deliver_comment(event).code]
  end
end

When('GitHub delivers that comment') do
  Nonnative.start
  @comment_response = Abgleich.deliver_comment(@comment_event, signature: @signature)
end

When('GitHub redelivers that comment after the worker restarts') do
  Nonnative.start
  @comment_response = Abgleich.deliver_comment(@comment_event)
end

When('GitHub delivers the same automerge comment twice') do
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab automerge')
  Nonnative.start
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(204)
  @comment_response = Abgleich.deliver_comment(@comment_event)
end

When('GitHub delivers the same automerge comment concurrently') do
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab automerge')
  Nonnative.start
  requests = Array.new(2) { Thread.new { Abgleich.deliver_comment(@comment_event) } }
  responses = requests.map(&:value)
  expect(responses.map(&:code) - [204, 503]).to be_empty, 'expected completion or a busy response for concurrent deliveries'
  @comment_response = responses.find { |response| response.code == 204 }
  expect(@comment_response).not_to be_nil, 'expected one concurrent command to complete'
end

When('a second {string} request arrives during an active delivery and is retried later') do |command|
  Abgleich.github.add_pull('another-contribution', auto_merge: false, current: true)
  first = Abgleich.github.add_comment('contribution', body: "/ab #{command}")
  @comment_event = Abgleich.github.add_comment('another-contribution', body: "/ab #{command}")
  comment_id = @comment_event.fetch(:comment).fetch('id')
  Nonnative.start

  while_webhooks_wait_for_github([first, [:comment, first.fetch(:comment).fetch('id')]]) do
    @busy_response = Abgleich.deliver_comment(@comment_event)
    @busy_reactions = Abgleich.github.comment_reactions(comment_id)
  end

  expect(Abgleich.github.comment_reactions(first.fetch(:comment).fetch('id'))).to eq(%w[eyes +1])
  @comment_response = Abgleich.deliver_comment(@comment_event)
end

When('GitHub redelivers an automerge comment whose first response was lost') do
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab automerge')
  Nonnative.start
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(503)
  @comment_response = Abgleich.deliver_comment(@comment_event)
end

When('a maintainer requests auto-merge while token acquisition is slow') do
  event = Abgleich.github.add_comment('contribution', body: '/ab automerge')
  Nonnative.start unless Nonnative.started?
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  @comment_response = Abgleich.deliver_comment(event)
  @command_duration = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
end

Then('the comment delivery should return HTTP {int}') do |status|
  expect(@comment_response.code).to eq(status), "expected comment delivery HTTP #{status}, got #{@comment_response.code}"
end

Then('every comment delivery should return HTTP {int} without feedback') do |expected_status|
  @comment_deliveries.each do |body, id, status|
    expect(status).to eq(expected_status), "expected HTTP #{expected_status} for comment #{body.inspect}, got #{status}"
    reactions = Abgleich.github.comment_reactions(id)
    expect(reactions).to be_empty, "expected no feedback for comment #{body.inspect}, got #{reactions.inspect}"
  end
end

Then('the overlapping command should return HTTP 503 without feedback') do
  expect(@busy_response.code).to eq(503), 'expected the occupied command slot to reject the overlapping delivery'
  expect(@busy_reactions).to be_empty, 'expected rejection before GitHub reaction feedback'
end

Then(/^exactly (\d+) label requests? should reach GitHub$/) do |count|
  expect(Abgleich.github.label_requests).to eq(count.to_i), "expected #{count} label requests at GitHub"
end

Then('branch {string} should have no automerge label') do |branch|
  labels = Abgleich.github.pull_state(branch).fetch(:labels).map { |label| label.fetch(:name) }
  expect(labels).not_to include('automerge'), "expected the removed automerge label on #{branch} to stay removed"
end

Then('the installation token should be renewed') do
  wait_for { Abgleich.github.token_requests }.to be >= 2, 'expected installation-token renewal without restarting the worker'
end

Then('the command should finish within one second') do
  expect(@command_duration).to be < 1, 'expected the command deadline to bound waiting for another token request'
end
