# frozen_string_literal: true

Given('GitHub has repositories with stale auto-merge branches:') do |table|
  Abgleich.github.clear_repositories

  table.hashes.each do |row|
    repository = row.fetch('repository')
    options = { archived: row['state'] == 'archived', disabled: row['state'] == 'disabled', private: row['state'] == 'private',
                auto_merge: row['state'] != 'auto-merge disabled' }

    Abgleich.github.add_repository(repository, **options)
    Abgleich.github.add_pull(row.fetch('branch'), repository:)
  end
end

Given('the repositories span multiple pages') do
  Abgleich.github.paginate_repositories
end

Given('GitHub has no repositories') do
  Abgleich.github.clear_repositories
end

Given('the App installation belongs to account {string}') do |owner|
  Abgleich.github.authenticated_owner = owner
end

Given('a later repository page is unavailable') do
  Abgleich.github.fail_with('discovery page')
end

Given('repository {string} fails with {string}') do |repository, failure|
  Abgleich.github.fail_repository(repository, failure)
end

Given('reading pull request {int} in repository {string} fails with {string}') do |number, repository, failure|
  Abgleich.github.fail_pull_read(repository, number, failure)
end

Given('GitHub limits repository {string} with a retry deadline {word} the quota reset') do |repository, order|
  reset_at = Time.at(Time.now.to_i + 120).utc
  @later_deadline = order == 'before' ? reset_at : reset_at + 120
  retry_after = order == 'before' ? '1' : @later_deadline.httpdate
  @quota_headers = { 'X-GitHub-Request-Id' => 'EBA2:2F5272:896816:C59EF3:6AEB31E5', 'Retry-After' => retry_after,
                     'X-RateLimit-Remaining' => '0', 'X-RateLimit-Reset' => reset_at.to_i.to_s }
  Abgleich.github.exhaust_repository_quota(repository, @quota_headers)
end

Given('the worker has successfully checked the existing repositories') do
  Nonnative.start
  expect_successful_check('automerge')
end

Given('a repository timeout has interrupted a sweep') do
  Nonnative.start
  wait_for { Abgleich.job_logs('automerge').last }.to include('error' => a_string_including('context deadline exceeded'))
  expect_healthy_worker
end

Given('secondary throttling has interrupted the scheduled check') do
  Nonnative.start unless Nonnative.started?
  throttled = a_hash_including('level' => 'error', 'error' => a_string_including('github: rate limit reached'))
  wait_for { Abgleich.job_logs('automerge') }.to include(throttled)
  @installation_pause = Abgleich.logs.find { |record| record['msg'] == 'paused GitHub installation requests' }
  expect(@installation_pause).to include('resume_at' => a_string_matching(/.+/))
  expect_healthy_worker
end

Given('a successful comment uses the last of the primary quota while GitHub holds a sweep request') do
  Abgleich.github.pause_pull_listing
  Abgleich.github.fail_with('exhausted quota after comment feedback')
  Abgleich.github.fail_repository(Abgleich::GitHubRepository::DEFAULT_REPOSITORY, 'secondary rate limit without metadata')
  Nonnative.start
  wait_for { Abgleich.github.progress.fetch(:scans) }.to eq(1), 'expected the scheduled pull listing to reach GitHub'
  event = Abgleich.github.add_comment('contribution', body: '/ab status')
  expect(Abgleich.deliver_comment(event).code).to eq(204), 'expected the first status command to complete during the sweep'
  expect(Abgleich.github.comment_reactions(event.fetch(:comment).fetch('id'))).to include('+1')
ensure
  Abgleich.github.resume_pull_listing
end

Given("GitHub's retry delay has elapsed while its quota is still exhausted") do
  retry_deadline = Time.iso8601(@installation_pause.fetch('time')) + Integer(@quota_headers.fetch('Retry-After'))
  wait_for { Time.now }.to be >= retry_deadline, 'expected the shorter retry delay to elapse before delivering the repository event'
  expect(Time.now).to be < Time.at(Integer(@quota_headers.fetch('X-RateLimit-Reset'))), 'expected primary quota to remain exhausted'
end

When('GitHub notifies the worker about repository {string}') do |repository|
  @repository_discoveries = Abgleich::GitHubService.request_counts.fetch(:repository_discoveries)
  notification = Abgleich.github.repository_notification(repository:)
  expect(Abgleich.deliver_event('push', notification).code).to eq(204), "expected #{repository} notification to be queued"
end

When('repository {string} recovers') do |repository|
  Abgleich.github.fail_repository(repository, nil)
end

When('GitHub adds repository {string} with stale auto-merge branch {string}') do |repository, branch|
  Abgleich.github.add_repository(repository)
  Abgleich.github.add_pull(branch, repository:)
end

When('the repository disables {string} during the sweep') do |setting|
  option = { 'auto-merge' => :auto_merge, 'squash merging' => :squash_merge }.fetch(setting)
  Abgleich.github.add_repository(Abgleich::GitHubRepository::DEFAULT_REPOSITORY, **{ option => false })
  Abgleich.github.resume_pull_listing
end

Then('no sweep mutations should reach GitHub') do
  expect_no_automation_mutations
end

Then('the event should finish without sending installation requests') do
  outcome = a_hash_including('msg' => 'automerge event finished', 'error' => a_string_including('github: rate limit reached'))
  wait_for { Abgleich.logs }.to include(outcome)
  discoveries = Abgleich::GitHubService.request_counts.fetch(:repository_discoveries)
  expect(discoveries).to eq(@repository_discoveries), 'expected the event to defer installation discovery'
  expect(Abgleich.github.progress.fetch(:scans)).to eq(1), 'expected GitHub to receive one pull request listing attempt'
  expect_no_automation_mutations
end

Then('the installation cooldown should last {int} second(s)') do |seconds|
  delay = Time.iso8601(@installation_pause.fetch('resume_at')) - Time.iso8601(@installation_pause.fetch('time'))
  expect(delay.ceil).to eq(seconds), "expected the installation cooldown to last #{seconds} seconds"
end

Then('the comment should make no installation API requests') do
  paths = Abgleich.github.request_paths_for(@comment_response.headers.fetch(:request_id))
  expect(paths).to contain_exactly("/app/installations/#{Abgleich::INSTALLATION_ID}")
end

Then("the pause should record GitHub's rate limit evidence and the later deadline") do
  expect(@installation_pause).to include(
    'http_status' => 403, 'github_request_id' => @quota_headers.fetch('X-GitHub-Request-Id'),
    'retry_after' => @quota_headers.fetch('Retry-After'), 'rate_limit_remaining' => @quota_headers.fetch('X-RateLimit-Remaining'),
    'rate_limit_reset' => @quota_headers.fetch('X-RateLimit-Reset')
  )
  expect(Time.iso8601(@installation_pause.fetch('resume_at'))).to eq(@later_deadline), "expected GitHub's later deadline"
end

Then('the worker should log one resumption at or after the cooldown deadline') do
  resumed = Abgleich.logs.select { |record| record['msg'] == 'resumed GitHub installation requests' }
  expect(resumed.size).to eq(1), 'expected one resumption of installation requests'
  expect(Time.iso8601(resumed.first.fetch('time'))).to be >= Time.iso8601(@installation_pause.fetch('resume_at'))
end

Then('branch {string} in repository {string} should be rebased') do |branch, repository|
  wait_for { Abgleich.github.rebased?(branch, repository) }.to be(true), "expected #{repository} branch #{branch} to be rebased"
end

Then('the repositories should have these branch outcomes:') do |table|
  wait_for { Abgleich.job_logs('automerge') }.not_to be_empty

  table.hashes.each do |row|
    repository, branch, outcome = row.values_at('repository', 'branch', 'outcome')
    expected = outcome == 'rebased'
    wait_for { Abgleich.github.rebased?(branch, repository) }.to be(expected), "expected #{repository} branch #{branch} to be #{outcome}"
  end
end

Then('no repositories should have been checked') do
  expect(Abgleich.github.progress.fetch(:scans)).to eq(0), 'expected discovery failure to prevent repository checks'
  expect(Abgleich::GitHubService.request_counts.fetch(:mutation_requests)).to eq(0), 'expected no rebases after discovery failure'
  expect_no_accepted_rebases
end

Then('the failure should identify repository {string}') do |repository|
  wait_for { Abgleich.job_logs('automerge') }.to include(a_hash_including('error' => a_string_including(repository)))
end

Then('the first check should stop at repository {string} before repository {string}') do |limited, later|
  wait_for { Abgleich.job_logs('automerge').first }.to include('error' => a_string_including(limited))
  error = Abgleich.job_logs('automerge').first.fetch('error')
  expect(error).not_to include(later), 'expected throttling to stop the sweep before the later failure'
end

Then('the first check should stop before pull request {int} in repository {string}') do |number, repository|
  wait_for { Abgleich.job_logs('automerge').first }.to include('error' => a_string_including(repository))
  error = Abgleich.job_logs('automerge').first.fetch('error')
  expect(error).not_to include("pull request ##{number}"), "expected throttling to skip #{repository} pull request ##{number}"
end

Then('the check should report a permission denial for pull request {int} and throttling for pull request {int}') do |denied, limited|
  failures = Abgleich.job_logs('automerge').first.fetch('error').lines
  expect(failures).to include(a_string_matching(/pull request ##{denied}: .*403 Resource not accessible by integration/),
                              a_string_matching(/pull request ##{limited}: .*429 Rate limit exceeded/))
end

Then('the first check should leave repository {string} unchecked') do |repository|
  expect(Abgleich.github.requested_path?("/repos/#{repository}")).to be(false), "expected no settings read for #{repository}"
end

Then('accepted rebases should identify their repositories') do
  wait_for { Abgleich.rebase_logs }.to contain_exactly(
    a_hash_including('repository' => 'alexfalkowski/infraops', 'pull_request' => 1, 'branch' => 'feature'),
    a_hash_including('repository' => 'alexfalkowski/private', 'pull_request' => 1, 'branch' => 'feature')
  )
end
