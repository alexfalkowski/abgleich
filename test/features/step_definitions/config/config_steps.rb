# frozen_string_literal: true

Given('the CI completion check is configured as a list') do
  Abgleich.use_config('events_invalid_completion')
end

Given('the App private key is {string}') do |state|
  Abgleich.prepare_github_key(state)
end

Given('the webhook secret comes from {string} with {string} content') do |source, content|
  Abgleich.prepare_github_webhook(content:, source:)
end

Given('the App installation is not configured') do
  Abgleich.use_config('app_missing')
end

Given('the worker is configured with {string}') do |problem|
  profile = {
    'a missing AI provider URL' => 'ai_url_missing',
    'a remote AI provider URL on HTTP' => 'ai_url_insecure',
    'a missing Go module proxy URL' => 'review_module_proxy_missing',
    'a missing Einblick token' => 'diagnose_release_missing_token',
    'an empty Einblick token file' => 'diagnose_release_empty_token',
    'TLS client credentials for the Go module proxy' => 'review_module_proxy_tls_credentials',
    'token credentials for the Go module proxy' => 'review_module_proxy_token',
    'URL credentials for the Go module proxy' => 'review_module_proxy_url_credentials'
  }.fetch(problem)
  Abgleich.use_config(profile)
end

Given('the installation token approaches expiry after one second') do
  Abgleich.github.token_lifetime = 61
end

Given('installation-token renewal becomes {string} during a check') do |condition|
  failure = { 'available' => 'installation token renewal', 'rate limited' => 'installation token renewal rate limit',
              'secondarily limited' => 'installation token renewal secondary limit',
              'primary quota spent' => 'installation token renewal primary limit',
              'stalled after a retry instruction' => 'installation token renewal stalled',
              'secondarily limited without timing' => 'installation token renewal secondary without timing',
              'primary quota spent without timing' => 'installation token renewal primary without timing',
              'permission denied' => 'installation token renewal permission',
              'denied with an invalid retry time' => 'installation token renewal invalid retry',
              'validation refused' => 'installation token renewal validation',
              'unavailable' => 'installation token renewal HTTP' }.fetch(condition)
  Abgleich.github.token_lifetime = 61
  Abgleich.github.fail_with(failure)
  Abgleich.use_config('renewal')
end

Given('the first check stops at throttled installation-token renewal with HTTP {int}') do |status|
  Nonnative.start
  expect_failed_check('automerge')
  error = Abgleich.job_logs('automerge').first.fetch('error')
  expect(error).to include('github: rate limit reached', 'pull request #1:')
  expect(error).not_to include('pull request #2:', 'alexfalkowski/later')
  @installation_pause = Abgleich.logs.find { |record| record['msg'] == 'paused GitHub installation requests' }
  expect(@installation_pause).to include('http_status' => status)
  @installation_requests = Abgleich::GitHubService.request_counts.fetch(:installation_requests)
  expect(@installation_requests - Abgleich.github.token_requests).to eq(1), 'expected one throttled renewal after pull request listing'
  expect(Abgleich.github.unchanged?).to be(true), 'expected renewal throttling to leave every branch unchanged'
  expect_no_accepted_rebases
  expect_healthy_worker
end

Given('the worker cannot authenticate when checking branch {string}') do |branch|
  Abgleich.github.add_pull(branch)
  Abgleich.prepare_github_key('unrecognized')
  Nonnative.start
  expect_failed_check('automerge')
  expect(Abgleich.github.unchanged?).to be(true)
  expect_healthy_worker
end

When('the operator starts the worker') do
  @start_error = nil
  Nonnative.start
rescue StandardError => e
  @start_error = e
end

When('the worker restarts with valid App credentials') do
  Abgleich.restart { Abgleich.prepare_github_key('valid') }
end

Then('the worker should refuse to start') do
  expect(@start_error).to be_a(Nonnative::StartError)
end

Then('the worker should refuse to start because of the App private key') do
  expect(@start_error).to be_a(Nonnative::StartError)
  log = Nonnative.configuration.process_by_name('server').log
  expect(File.read(log)).to include('private key'), 'expected startup to fail while loading the GitHub App private key'
end

Then('the startup error for the Go module proxy should say {string}') do |reason|
  log = Nonnative.configuration.process_by_name('server').log
  expect(File.read(log)).to include("review.module_proxy: #{reason}")
end

Then('GitHub should receive one installation check per sweep and {int} for comment commands') do |command_checks|
  wait_for { Abgleich.job_logs('automerge').length }.to be >= 2, 'expected at least two completed sweeps to check installation freshness'
  wait_for do
    counts = Abgleich::GitHubService.request_counts
    counts.fetch(:installation_checks) - counts.fetch(:repository_discoveries)
  end.to eq(command_checks), "expected one installation check per sweep and #{command_checks} for comment commands"
end

Then('a later scheduled check should defer installation-token renewal during the cooldown') do
  expect(@installation_pause).to include('retry_after' => '5')
  wait_for { Abgleich.job_logs('automerge').length }.to be >= 2, 'expected a second scheduled check during the cooldown'
  check = Abgleich.job_logs('automerge').fetch(1)
  expect(check.fetch('error')).to include('github: rate limit reached')
  expect(Time.iso8601(check.fetch('time'))).to be < Time.iso8601(@installation_pause.fetch('resume_at'))
  installation_requests = Abgleich::GitHubService.request_counts.fetch(:installation_requests)
  expect(installation_requests).to eq(@installation_requests), 'expected no additional token requests during the cooldown'
end

Then('the first check should report HTTP {int} renewal failures across pull requests and repositories') do |status|
  expect_failed_check('automerge')
  error = Abgleich.job_logs('automerge').first.fetch('error')
  expect(error).to include(status.to_s, 'pull request #1:', 'pull request #2:', 'alexfalkowski/later')
  expect(Abgleich.logs).not_to include(a_hash_including('msg' => 'paused GitHub installation requests'))
  failed_renewals = Abgleich::GitHubService.request_counts.fetch(:installation_requests) - Abgleich.github.token_requests
  expect(failed_renewals).to eq(3), 'expected three renewal failures across pull requests and repositories'
end
