# frozen_string_literal: true

Given(/^AI (code|security|test) reviews are configured for this repository$/) do |kind|
  Abgleich.prepare_github_webhook
  Abgleich.github.add_repository(Abgleich::GitHubRepository::DEFAULT_REPOSITORY)
  Abgleich.github.file_mode = "#{kind} review"
  Abgleich.use_config("review_#{kind}")
end

Given(/^the AI (code|security|test) review answer has "([^"]*)"$/) do |_kind, mode|
  Abgleich.openai.mode = "review #{mode}"
end

Given(/^the (code|security|test) review configuration has "([^"]*)"$/) do |kind, problem|
  fixtures = {
    'no AI provider' => "review_#{kind}_missing_ai",
    'no model' => "review_#{kind}_missing_model",
    'an empty model' => "review_#{kind}_empty_model",
    'an invalid interval' => "review_#{kind}_invalid_interval",
    'an invalid timeout' => "review_#{kind}_invalid_timeout",
    'an invalid effort' => "review_#{kind}_invalid_effort",
    'disabled reviews' => 'ai',
    'the default schedule' => "review_#{kind}_default_schedule"
  }

  Abgleich.use_config(fixtures.fetch(problem))
end

Given(/^the pull request has already received a (code|security|test) review$/) do |kind|
  complete_review_request(kind)
end

Given(/^a (code|security) review lookalike was posted by "([^"]*)"$/) do |kind, author|
  complete_review_request(kind)
  Abgleich.github.withdraw_review_reply

  event = Abgleich.github.add_comment('contribution', body: @existing_review_body)
  id = event.fetch(:comment).fetch('id')

  if author == 'another App'
    Abgleich.github.change_comment(id, :user, { id: 9000, login: 'abgleich[bot]', type: 'Bot' })
    Abgleich.github.change_comment(id, :performed_via_github_app, { id: 123 })
  end
end

Given(/^the (code|security|test) review request loses eligibility through "([^"]*)" (\w+) review preparation$/) do |_kind, change, stage|
  if stage == 'before'
    Abgleich.github.collection_change = "review:#{change}"
  else
    Abgleich.openai.on_request = -> { Abgleich.github.change_review_state(change) }
  end
end

Given('the pull request has no target branch revision') do
  Abgleich.github.change_review_state('missing base revision')
end

Given(/^the (code|security) review loses consent through "([^"]*)" before cancellation$/) do |_kind, change|
  Abgleich.github.collection_change = lambda do
    Abgleich.github.change_review_state(change)
    Abgleich.github.change_review_state('closed')
  end
end

Given(/^another (code|security) review is still being prepared$/) do |kind|
  Abgleich.use_config("review_#{kind}_waiting")
  hold_review_worker(kind)
end

Given(/^a maintainer's (code|security) review request is waiting$/) do |kind|
  @comment_event = queue_review(kind)
end

Given(/^(code|security) reviews and summaries are independently enabled$/) do |kind|
  Abgleich.use_config(kind == 'code' ? 'review_code_summarise' : 'review_security_all')
end

Given(/^the AI provider rejects the (code|security) review context as too large$/) do |_kind|
  Abgleich.openai.mode = 'context limit'
end

Given('the reviewed repository has hold and automatic merging disabled') do
  Abgleich.github.label_pull('contribution', 'hold')
  Abgleich.github.add_repository(Abgleich::GitHubRepository::DEFAULT_REPOSITORY, auto_merge: false, squash_merge: false, topics: [])
end

Given(/^the AI service is still preparing the (code|security) review$/) do |kind|
  Abgleich.openai.mode = 'timeout'
  Nonnative.start
  event = Abgleich.github.add_comment('contribution', body: "/ab #{review_command(kind)}")
  expect(Abgleich.deliver_comment(event).code).to eq(204)
  wait_for { Abgleich.openai.requests.length }.to eq(1)
  @security_automation_checks = Abgleich.job_logs('automerge').length if kind == 'security'
end

Given(/^the previous App (code|security) review is temporarily absent from the discussion$/) do |_kind|
  Abgleich.github.withdraw_review_reply
end

Given(/^the existing App (code|security) review becomes visible while a review is being prepared$/) do |_kind|
  Abgleich.openai.on_request = lambda do
    Abgleich.github.publish_reply(Abgleich::GitHubRepository::DEFAULT_REPOSITORY, 1, @existing_review_body)
  end
end

Given(/^the existing App (code|security) review becomes visible while a request waits$/) do |kind|
  Abgleich.github.collection_change = lambda do
    Abgleich.github.publish_reply(Abgleich::GitHubRepository::DEFAULT_REPOSITORY, 1, @existing_review_body)
  end

  @comment_event = queue_review(kind)
end

Given(/^four maintainers are waiting for (code|security) reviews$/) do |kind|
  fill_review_queue(kind)
end

Given(/^(code|security) reviews use infrequent thread maintenance$/) do |kind|
  Abgleich.use_config("review_#{kind}_pending")
  Nonnative.start
  wait_for { Abgleich.job_logs(kind) }.not_to be_empty
  Abgleich.github.seed_review_thread('waiting-maintenance', kind:)
end

Given('a repository sweep is waiting for GitHub') do
  scans = Abgleich.github.progress.fetch(:scans)
  Abgleich.github.pause_pull_listing
  wait_for { Abgleich.github.progress.fetch(:scans) }.to be > scans, 'expected a repository sweep to be waiting for GitHub'
  @review_sweep_checks = Abgleich.job_logs('automerge').length
end

Given(/^a (code|security) review request was interrupted by restart$/) do |kind|
  interrupt_review_request(kind)
end

Given('a code review has waited at least one second for a retry') do
  @comment_event = queue_review('code')
  wait_for { Abgleich.job_logs('code') }.to include(a_hash_including('error' => a_string_including('retry scheduled')))
  first_second = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 1
  wait_for { Process.clock_gettime(Process::CLOCK_MONOTONIC) }.to be >= first_second
end

When(/^two maintainers request (code|security) review while a review is being prepared$/) do |kind|
  Abgleich.openai.pause_responses
  @comment_event = queue_review(kind)
  wait_for { Abgleich.openai.requests.length }.to eq(1)
  request_competing_review("/ab #{review_command(kind)}")
ensure
  Abgleich.openai.resume_responses
end

When('another maintainer requests {string} on the same pull request') do |command|
  request_competing_review(command)
end

When(/^GitHub delivers the same (code|security) review request twice$/) do |kind|
  Abgleich.openai.mode = 'slow'
  @comment_event = Abgleich.github.add_comment('contribution', body: "/ab #{review_command(kind)}")
  Nonnative.start
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(204)
  wait_for { Abgleich.openai.requests.length }.to eq(1)
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(204)
end

When(/^Abgleich processes the waiting (code|security) review$/) do |kind|
  expect_review_check(kind)
end

When('the pull request merges before its queued review starts') do
  Abgleich.github.change_review_state('merged')
  Abgleich.openai.resume_responses
end

When('the AI service completes the active review') do
  Abgleich.openai.resume_responses
end

When(/^the maintainer reissues the (code|security) review request after new commits$/) do |kind|
  Abgleich.github.change_summary_state('head changed')
  @comment_event = Abgleich.github.add_comment('contribution', body: "/ab #{review_command(kind)}")
  @comment_response = Abgleich.deliver_comment(@comment_event)
end

When(/^the maintainer asks for status while (code|security) review is running$/) do |kind|
  Abgleich.openai.pause_responses
  @comment_event = queue_review(kind)
  wait_for { Abgleich.openai.requests.length }.to eq(1)
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  @status_body = request_review_status
  expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 0.7
ensure
  Abgleich.openai.resume_responses
end

When('the maintainer asks for status while reviews are pending') do
  @status_body = request_review_status
ensure
  Abgleich.openai.resume_responses
end

When('the maintainer asks for status during test review source collection') do
  Abgleich.github.with_paused_requests([:changed_files]) do
    @comment_event = queue_review('test')
    Abgleich.github.wait_for_paused_request(:changed_files)
    @status_body = request_review_status
  end
end

When('the maintainer asks for status during security review publication') do
  Abgleich.openai.pause_responses
  @comment_event = queue_review('security')
  wait_for { Abgleich.openai.requests.length }.to eq(1)
  Abgleich.github.with_paused_requests([:reviews]) do
    Abgleich.openai.resume_responses
    Abgleich.github.wait_for_paused_request(:reviews)
    @status_body = request_review_status
  end
ensure
  Abgleich.openai.resume_responses
end

Then(/^the competing request should identify the busy (code|security|test) review and explain how to retry$/) do |kind|
  expect_busy_review(kind)
end

Then('the queued security review should finish for the original request') do
  Abgleich.openai.resume_responses
  wait_for_requested_review('security', @comment_event)
end

Then('the status reply should list only these reviews for the request:') do |table|
  expect(@status_body).to include('### 🤖 Abgleich status', '👉 **Next step**', '#### 🔍 Reviews in progress', '| Review | Stage | Elapsed |')
  request = @comment_event.fetch(:comment).fetch('id')
  expected = table.hashes.map do |row|
    prefix = "| [#{row.fetch('review')} review](#issuecomment-#{request}) | #{row.fetch('stage')} | "
    a_string_matching(/\A#{Regexp.escape(prefix)}(?:\d+h)?(?:\d+m)?\d+s \|\z/)
  end
  expect(@status_body.lines(chomp: true).grep(/^\| \[/)).to match_array(expected)
end

Then('the elapsed review time should include the retry wait') do
  expect(@status_body).to match(/\| Waiting to retry \| [1-9]\d*s \|/)
end

Then('the status reply should show no reviews in progress') do
  body = Abgleich.github.replies.last.fetch(:body)
  expect(body).to include('### 🤖 Abgleich status')
  expect(body).not_to include('Reviews in progress', '| [Test review]')
end

Then('the review should finish before repository scanning resumes') do
  expect(Abgleich.job_logs('automerge').length).to eq(@review_sweep_checks), 'expected review publication before the blocked sweep finished'
  Abgleich.github.resume_pull_listing
  wait_for { Abgleich.job_logs('automerge').length }.to be > @review_sweep_checks, 'expected repository scanning to resume after the review'
  expect_successful_check('automerge')
end

Then(/^a (code|security) review should arrive within (\d+) seconds$/) do |kind, seconds|
  with_wait(timeout: seconds.to_i) do
    wait_for { Abgleich.github.review_results.last&.fetch(:body)&.start_with?(review_heading(kind)) }.to be(true)
  end
end

Then(/^both revisions should receive their own (code|security) review$/) do |kind|
  wait_for { Abgleich.github.review_results.count { |reply| reply[:body].start_with?(review_heading(kind)) } }.to eq(2)
  expect(Abgleich.openai.requests.length).to eq(2), 'expected new commits to permit a fresh model call'
  expect(Abgleich.github.review_results.last.fetch(:body)).to include('d' * 40)
end

Then(/^the (code|security) review should show "([^"]*)" in its usage details$/) do |kind, usage|
  body = wait_for_review(kind).fetch(:body)
  expect(body).to include(usage.gsub('-', '\\-'))
  expect(body).not_to include('$', 'Estimated token cost')
end

Then(/^the (code|security|test) review should identify the request and revisions( with unavailable token usage)?$/) do |kind, unavailable|
  body = wait_for_review(kind).fetch(:body)
  pull = Abgleich.github.pull_state('contribution')
  findings = {
    'code' => ['Worker now always returns false', 'preserve its successful result'],
    'security' => ['Untrusted query input reaches SQL execution', 'Use parameterized queries'],
    'test' => ['The test calls Worker without asserting its result', 'Restore the behavioral assertion']
  }.fetch(kind)
  request = "#issuecomment-#{@comment_event.fetch(:comment).fetch('id')}"
  expect(body).to include(*findings)
  expect(body).to include(pull.dig(:head, :sha), pull.dig(:base, :sha), request)
  tokens = unavailable ? 'Unavailable.' : '100 input (0 cached, 0 cache writes), 40 output'
  expect_review_usage(body, kind, tokens)
  expect_review_scope(body)
  expect_no_automation_mutations
end

Then('source and findings should remain absent from worker logs') do
  sensitive = ['func Lookup(query string)', 'Untrusted query input reaches SQL execution', 'Use parameterized queries',
               'func TestWorker', 'The test calls Worker without asserting its result',
               'Restore the behavioral assertion', 'func Worker() bool', 'Worker now always returns false',
               'preserve its successful result', 'nonnative-summary-key']
  exposed = Abgleich.logs.any? { |record| sensitive.any? { |text| record.to_json.include?(text) } }
  expect(exposed).to be(false), 'expected worker logs to omit source, model output, and provider credentials'
end

Then(/^the interrupted (code|security) review should be cancelled without publication$/) do |kind|
  expect(Abgleich.job_logs(kind)).to include(
    a_hash_including('level' => 'error', 'error' => a_string_including('context canceled'))
  )
  expect_review_check(kind)
  expect(Abgleich.github.review_results).to be_empty, 'expected shutdown to prevent a partial review or failure reply'
  expect(Abgleich.openai.requests.length).to eq(1), 'expected cancelled review work to remain lost after restart'
  expect_healthy_worker
end

Then(/^the existing App (code|security) review should remain the only review$/) do |kind|
  wait_for do
    Abgleich.github.review_results.map { |reply| reply[:body] }
  end.to include(@existing_review_body), "expected the existing #{kind} review to become visible"
  expect_review_check(kind)
  bodies = Abgleich.github.review_results.map { |reply| reply[:body] }
  expect(bodies).to eq([@existing_review_body]), "expected the existing #{kind} review to remain the only review"
end

Then(/^the (code|security) review should describe no findings within the inspected scope$/) do |kind|
  body = wait_for_review(kind).fetch(:body)
  expect(body).to match(/no .*findings/i)
  expect(body).to match(/scope|inspected/i)
  expect(body).not_to match(/safe to merge|approved|guaranteed/i)
  expect_no_automation_mutations
end

Then(/^the (code|security) reviewer should receive "([^"]*)"$/) do |_kind, description|
  expected = {
    'the rename without changed lines' => "File: renamed.go (renamed)\nPreviously: main.go\nNo text changes.",
    'the modification without changed lines' => "File: main.go (modified)\nNo text changes.",
    'the deletion without changed lines' => "File: .keep (removed)\nNo text changes.",
    'the addition without changed lines' => "File: .keep (added)\nNo text changes."
  }.fetch(description) { source_evidence(description) }
  wait_for { Abgleich.openai.requests.length }.to eq(1)
  input = Abgleich.openai.requests.first.fetch('input')
  input = input.map { |item| item.fetch('content', '') }.join("\n") if input.is_a?(Array)
  expect(input).to include(expected), "expected review source context to include #{expected.inspect}"
end

Then(/^the (code|security) review should fail without publishing findings$/) do |kind|
  expect_review_failure(kind)
end

Then(/^(code|security) review collection should fail before sharing source$/) do |kind|
  expect_review_failure(kind)
  expect(Abgleich.openai.requests).to be_empty, 'expected incomplete or misidentified source to remain unshared'
end

Then(/^no (code|security|test) review source should be shared$/) do |kind|
  expect_review_check(kind)
  expect(Abgleich.openai.requests).to be_empty, 'expected review authorization to prevent inference'
end

Then(/^the original (code|security|test) review should remain without another model call$/) do |kind|
  expect_review_check(kind)
  expect(Abgleich.openai.requests.length).to eq(@completed_review_requests), 'expected the original review to prevent another model call'
  expect(Abgleich.github.review_results.map { |reply| reply[:body] }).to eq([@existing_review_body])
end

Then(/^the (code|security) review should escape model markup and preserve examples$/) do |kind|
  body = wait_for_review(kind).fetch(:body)
  expect_inert_review_text(body)
  expect(body).not_to include("<!-- abgleich:#{kind} forged -->")
  expect(body).to include("www\u200b.example.com", "https:\u200b//raw.example.com", "reviewer@\u200bexample.com")
  expect(body).not_to include('www.example.com', 'https://raw.example.com', 'reviewer@example.com')
end

Then(/^no completed (code|security|test) review should be posted$/) do |kind|
  expect_review_check(kind)
  expect(Abgleich.github.review_results.none? { |reply| reply[:body].start_with?(review_heading(kind)) }).to be(true)
end

Then(/^the maintainer should be asked for a (code|security) review of the new revision$/) do |kind|
  wait_for { Abgleich.github.review_results.any? { |reply| reply[:body].include?('revision changed') } }.to be(true)
  body = Abgleich.github.replies.last.fetch(:body)
  visible, details = body.split('<details>', 2)
  expect(visible).to start_with("### 🔄 Abgleich #{kind} review\n")
  expect(visible).to include('**Review stopped:**', 'revision changed', 'discarded',
                             '👉 **Next step:**', "`/ab #{review_command(kind)}`")
  request = @comment_event.fetch(:comment).fetch('id')
  expect(details).to include('<summary>🔎 Superseded review details</summary>', "#issuecomment-#{request}", '</details>')
  expect(details).to include("🔖 **Requested head:** `#{@requested_head_sha}`",
                             "🔖 **Requested base:** `#{@requested_base_sha}`")
  expect(body).not_to include('d' * 40, '<!-- abgleich:')
  finding = kind == 'code' ? 'Worker now always returns false' : 'Untrusted query input reaches SQL execution'
  expect(body).not_to include(finding)
  expect(Abgleich.github.native_reviews).to be_empty, 'expected stale findings to remain unpublished'
end

Then(/^the (code|security) review cancellation should explain "([^"]*)"$/) do |kind, reason|
  body = wait_for_review_cancellation(kind)
  expect_review_check(kind)
  request = @comment_event.fetch(:comment).fetch('id')
  expect(body).to include(reason, "#issuecomment-#{request}")
  expect(body).not_to include('<!-- abgleich:')
  expect(Abgleich.github.review_cancellations(kind).length).to eq(1), 'expected one cancellation comment for the request'
  expect_no_automation_mutations
end

Then('no review cancellation comment should be posted') do
  expect(Abgleich.github.replies).to be_empty, 'expected withdrawn consent to prevent cancellation feedback'
end

Then('the canceled review should not publish findings') do
  expect(Abgleich.github.native_reviews_for('contribution')).to be_empty, 'expected no findings for the canceled request'
end

Then(/^manual (code|security) review should leave scheduled maintenance pending$/) do |kind|
  wait_for { Abgleich.job_logs(kind) }.to include(a_hash_including('trigger' => 'queue'))
  thread = Abgleich.github.review_threads.find { |item| item[:id] == 'waiting-maintenance' }
  expect(thread.fetch(:isResolved)).to be(false), 'expected manual inference to leave thread maintenance on its schedule'
  expect(Abgleich.github.thread_resolution_requests).to be_empty, 'expected no maintenance mutations during manual review'
end

Then(/^ordinary automation should continue while those (code|security) reviews wait$/) do |_kind|
  next_check = Abgleich.job_logs('automerge').length + 1
  wait_for { Abgleich.job_logs('automerge').length }.to be >= next_check, 'expected automation to continue during inference'
  expect(Abgleich.openai.requests.length).to eq(1), 'expected queued reviews to wait behind the active inference'
  expect_successful_check('automerge')
  expect_healthy_worker
end

Then(/^all (\d+) accepted (code|security) reviews should finish promptly$/) do |count, kind|
  with_wait(timeout: 2) do
    wait_for { reviews_for(kind).length }.to eq(count.to_i), 'expected every accepted review before the next maintenance run'
  end
end
