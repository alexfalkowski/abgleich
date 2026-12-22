# frozen_string_literal: true

Given('release diagnosis is configured') do
  Abgleich.use_config('diagnose_release')
end

Given('a {string} pull request for the {string} application with release change scope {string}') do |kind, application, change|
  repository = kind == 'other repository' ? 'alexfalkowski/another' : Abgleich::GitHubRepository::DEFAULT_REPOSITORY
  Abgleich.github.add_repository(repository)
  Abgleich.github.add_release(application, repository:, merged: kind != 'unmerged', change:)
end

Given('the deployment evidence is {string}') do |evidence|
  check = Abgleich.github.pulumi_update
  failed = check.merge(conclusion: 'failure', output: { text: 'check-output-sensitive-text @everyone' })
  spoofed = check.merge(app: { id: 15_541, slug: 'pulumi' })
  preview = check.merge(id: 402, name: 'apps/prod - Preview')
  other = Abgleich.github.circleci_update('error', sha: Abgleich::GitHubRepository::Releases::RELEASE_PARENT)
  observations = {
    'no deployment evidence' => {},
    'CircleCI status for another commit' => { statuses: [other] },
    'CircleCI error without a Pulumi update' => { statuses: [Abgleich.github.circleci_update('error')] },
    'successful Pulumi and pending CircleCI' => { checks: [check], statuses: [Abgleich.github.circleci_update('pending')] },
    'successful Pulumi and failed CircleCI' => { checks: [check], statuses: [Abgleich.github.circleci_update('failure')] },
    'successful Pulumi' => { checks: [check] },
    'failed Pulumi' => { checks: [failed] },
    'superseded failure' => { checks: [failed.merge(id: 400), check] },
    'active Pulumi' => { checks: [check.merge(status: 'in_progress', conclusion: nil, completed_at: nil)] },
    'spoofed and preview checks' => { checks: [spoofed, preview] }
  }
  Abgleich.github.set_release_evidence(**observations.fetch(evidence))
end

Given('Pulumi reports a successful update with details URL {string}') do |url|
  check = Abgleich.github.pulumi_update.merge(details_url: url.empty? ? nil : url)
  Abgleich.github.set_release_evidence(checks: [check])
end

Given('GitHub cannot read the {string} deployment evidence') do |source|
  failures = { 'Pulumi' => 'checks access', 'CircleCI' => 'statuses access' }
  Abgleich.github.fail_with(failures.fetch(source))
end

Given('the deployment job status has {string}') do |publisher|
  creators = { 'no creator' => nil, 'another creator' => { id: 676_532 } }
  status = Abgleich.github.circleci_update('error').merge(creator: creators.fetch(publisher)).compact
  Abgleich.github.set_release_evidence(statuses: [status])
end

Given('the release telemetry lookup returns {string}') do |mode|
  Abgleich.github.release_telemetry = mode
end

Given('the diagnosis model returns {string}') do |mode|
  Abgleich.openai.mode = mode
end

Given('a successful Pulumi update appears during diagnosis') do
  Abgleich.github.on_release_status = -> { Abgleich.github.set_release_evidence(checks: [Abgleich.github.pulumi_update]) }
end

Given('Pulumi checks become unavailable while the diagnosis model is answering') do
  Abgleich.openai.on_request = -> { Abgleich.github.fail_with('checks access') }
end

Given('a new Pulumi update succeeds while the diagnosis model is answering') do
  check = Abgleich.github.pulumi_update.merge(id: 402, details_url: 'https://app.pulumi.com/alexfalkowski/apps/prod/updates/402')
  Abgleich.openai.on_request = -> { Abgleich.github.set_release_evidence(checks: [check]) }
end

Given('the CircleCI job fails while the diagnosis model is answering') do
  Abgleich.openai.on_request = lambda do
    Abgleich.github.set_release_evidence(checks: [Abgleich.github.pulumi_update], statuses: [Abgleich.github.circleci_update('failure')])
  end
end

Given('the maintainer loses write access when GitHub reports deployment status') do
  Abgleich.github.on_release_status = -> { Abgleich.github.set_collaborator('maintainer', id: 77, permission: 'read') }
end

Given('the merge revision changes while the diagnosis model is answering') do
  Abgleich.openai.on_request = -> { Abgleich.github.replace_release_revision }
end

Given('the maintainer loses write access while the diagnosis model is answering') do
  Abgleich.openai.on_request = -> { Abgleich.github.set_collaborator('maintainer', id: 77, permission: 'read') }
end

When('the maintainer requests release diagnosis') do
  @diagnosis_event = Abgleich.github.add_comment('release', body: '/ab diagnose release')
  Nonnative.start
  expect(Abgleich.deliver_comment(@diagnosis_event).code).to eq(204)
end

When('GitHub redelivers the release diagnosis request') do
  expect(Abgleich.deliver_comment(@diagnosis_event).code).to eq(204)
end

When('the maintainer makes a fresh release diagnosis request') do
  @diagnosis_event = Abgleich.github.add_comment('release', body: '/ab diagnose release')
  expect(Abgleich.deliver_comment(@diagnosis_event).code).to eq(204)
end

Then('the release diagnosis includes {string}') do |text|
  wait_for { Abgleich.github.replies.last&.fetch(:body, '') }.to include(text)
end

Then('the release diagnosis is:') do |markdown|
  id = @diagnosis_event.fetch(:comment).fetch('id')
  expected = format(markdown, merge_sha: Abgleich::GitHubRepository::Releases::RELEASE_SHA, request_id: id)
  expected += "\n\n<!-- abgleich:diagnose-release:v1:#{id} -->"
  wait_for { Abgleich.github.replies.last&.fetch(:body) }.to eq(expected)
end

Then('there is exactly {int} release diagnosis reply') do |count|
  expect(Abgleich.github.replies.length).to eq(count)
end

Then('the worker reuses the published release diagnosis') do
  baseline = Abgleich.job_logs('diagnose release').length
  wait_for { Abgleich.job_logs('diagnose release').length }.to be >= baseline + 2
  expect(Abgleich.github.replies.length).to eq(1), 'expected redelivery to reuse the existing App reply'
  expect(Abgleich.openai.requests.length).to eq(1), 'expected redelivery to skip inference'
end

Then('the release diagnosis is rejected') do
  id = @diagnosis_event.fetch(:comment).fetch('id')
  wait_for { Abgleich.github.comment_reactions(id) }.to include('confused')
  expect(Abgleich.github.replies).to be_empty
end

Then('no deployment telemetry or diagnosis model is contacted') do
  expect(Abgleich.github.release_telemetry_requests).to be_empty
  expect(Abgleich.openai.requests).to be_empty
end

Then('no deployment telemetry is requested') do
  expect(Abgleich.github.release_telemetry_requests).to be_empty
end

Then('sensitive evidence stays out of model requests, replies, and worker logs') do
  expect(Abgleich.openai.requests).to contain_exactly(a_hash_including('store' => false))
  visible = [Abgleich.openai.requests, Abgleich.github.replies, Abgleich.logs].to_json
  sensitive = %w[older-version-sensitive-text excluded-warning-text excluded-fatal-text
                 manifest-context-sensitive-text check-output-sensitive-text nonnative-einblick-token]
  sensitive.each { |value| expect(visible).not_to include(value) }
end

Then('the worker discards the release diagnosis') do
  id = @diagnosis_event.fetch(:comment).fetch('id')
  wait_for { Abgleich.github.comment_reactions(id) }.to include('+1')
  baseline = Abgleich.job_logs('diagnose release').length
  wait_for { Abgleich.job_logs('diagnose release').length }.to be >= baseline + 2
  expect(Abgleich.github.replies).to be_empty
end

Then('the diagnosis model receives the version-matched configuration error') do
  input = Abgleich.openai.requests.last.fetch('input').to_json
  expect(input).to include('configuration rejected: unknown field queries.concurrency')
end

Then('the diagnosis model receives no telemetry counts') do
  input = Abgleich.openai.requests.last.fetch('input').to_json
  expect(input).not_to include('telemetry:')
  expect(input).not_to include('log [')
end

Then('the diagnosis model receives a bounded sample of the five errors') do
  input = Abgleich.openai.requests.last.fetch('input').to_json
  expect(input).to include('Einblick reported 5 error records', 'Omitted log examples: 2', 'first failure', 'last failure')
  expect(input.scan('configuration rejected').size).to eq(1)
  expect(input).not_to include('second failure')
end

Then('the Einblick search is scoped to the released application and rollout') do
  expect(Abgleich.github.release_telemetry_requests).to contain_exactly(
    a_hash_including('service' => 'einblick', 'severity' => 'ERROR',
                     'startTime' => '2026-01-01T00:00:01Z', 'endTime' => '2026-01-01T00:05:05Z')
  )
end

Then('the Einblick search continues with the same filters') do
  first, *continued = Abgleich.github.release_telemetry_requests
  expect(first).to include('service' => 'einblick', 'severity' => 'ERROR',
                           'startTime' => '2026-01-01T00:00:01Z', 'endTime' => '2026-01-01T00:05:05Z')
  expect(continued).to eq((2..5).map { |page| first.merge('pageToken' => page.to_s) })
end

Then('the worker records one HTTP observation per Einblick request') do
  metrics = Nonnative.observability.metrics.body.lines
  counts = metrics.grep(/\Aabgleich_http_client_request_duration_seconds_count\{.*server_address="127\.0\.0\.1"/)
  expect(counts.sum { |line| Integer(line.split.last) }).to eq(Abgleich.github.release_telemetry_requests.size)
end

Then('the diagnosis model receives the final error message in full') do
  input = Abgleich.openai.requests.last.fetch('input').to_json
  expect(input).to include(Abgleich::EinblickService::LONG_ERROR)
end

Then('the diagnosis model is never contacted') do
  expect(Abgleich.openai.requests).to be_empty
end

Then('the diagnosis model is contacted once') do
  expect(Abgleich.openai.requests.length).to eq(1)
end

Then('the release diagnosis excludes {string}') do |text|
  expect(Abgleich.github.replies.last.fetch(:body)).not_to include(text)
end

Then('the worker accepts the release diagnosis request') do
  id = @diagnosis_event.fetch(:comment).fetch('id')
  expect(Abgleich.github.comment_reactions(id)).to contain_exactly('eyes', '+1')
  expect_successful_check('diagnose release')
end
