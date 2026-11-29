# frozen_string_literal: true

Given('every configured review has already completed') do
  Nonnative.start
  event = Abgleich.github.add_comment('contribution', body: '/ab review')
  expect(Abgleich.deliver_comment(event).code).to eq(204), 'expected the aggregate review request to be accepted'
  %w[code security].each { |kind| wait_for_requested_review(kind, event) }
end

Given('both reviewers approved an earlier revision') do
  Abgleich.openai.mode = 'review no findings'
  %w[code security].each do |kind|
    complete_review_request(kind)
    expect(reviews_for(kind).last.fetch(:state)).to eq('APPROVED')
    backdate_review(@comment_event)
  end
end

Given('the code review found blockers and the security review completed') do
  Abgleich.openai.mode = 'review inline findings'
  complete_review_request('code')
  backdate_review(@comment_event)
  Abgleich.openai.mode = 'review no findings'
  complete_review_request('security')
  backdate_review(@comment_event)
end

Given('the code review verified the fixes') do
  Abgleich.github.change_summary_state('head changed', revision: 'c' * 40)
  Abgleich.openai.mode = 'review follow-up cleared'
  complete_review_request('code')
  expect(@existing_review_body).to include('**Assessment:** Fixes verified.')
  backdate_review(@comment_event)
end

Given('the code review queue is full while both reviews are enabled') do
  Abgleich.openai.pause_responses
  4.times { |index| queue_branch_review('code', "code-review-queued-#{index}") }
  wait_for { Abgleich.openai.requests.length }.to eq(1), 'expected an active code review with three pending requests'
end

Given('the aggregate review is waiting behind active reviews') do
  Abgleich.openai.pause_responses
  queue_branch_review('code', 'busy-code-review')
  queue_branch_review('security', 'busy-security-review')
  wait_for { Abgleich.openai.requests.length }.to eq(2), 'expected both independent review jobs to be busy'
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab review')
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(204), 'expected both reviews to be queued'
end

When('GitHub delivers the same aggregate review request twice while reviews are running') do
  Abgleich.openai.pause_responses
  Nonnative.start
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab review')
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(204), 'expected both reviews to be queued'
  wait_for { Abgleich.openai.requests.length }.to eq(2), 'expected both reviews to be running before redelivery'
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(204), 'expected redelivery to reuse the running reviews'
  Abgleich.openai.resume_responses
end

When('the maintainer requests all reviews after fixing the blockers and after GitHub dismisses the stale approval') do
  Abgleich.github.change_summary_state('head changed', revision: 'c' * 40)
  Abgleich.openai.mode = 'review follow-up cleared'
  event = Abgleich.github.add_comment('contribution', body: '/ab review')
  expect(Abgleich.deliver_comment(event).code).to eq(204)
  @verification = wait_for_requested_review('code', event)
  expect_review_check('security')

  Abgleich.github.change_summary_state('head changed', revision: 'e' * 40)
  backdate_review(event)
  Abgleich.github.change_native_review(:state, 'DISMISSED')
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab review')
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(204)
end

When('the maintainer requests all reviews on new changes while the security queue is {string}') do |state|
  release = Queue.new
  Abgleich.openai.on_request = lambda do
    Abgleich.openai.on_request = nil
    release.pop(timeout: 3)
  end
  before = Abgleich.openai.requests.length
  queue_branch_review('security', 'busy-security-review')
  wait_for { Abgleich.openai.requests.length }.to eq(before + 1), 'expected the security reviewer to be busy'
  pending = Array.new(state == 'full' ? 3 : 0) { |index| queue_branch_review('security', "queued-security-review-#{index}") }

  Abgleich.github.change_summary_state('head changed', revision: 'c' * 40)
  Abgleich.openai.mode = 'review inline findings'
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab review')
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(pending.empty? ? 204 : 503)
  request = "#issuecomment-#{@comment_event.fetch(:comment).fetch('id')}"
  wait_for { reviews_for('code') }.to include(a_hash_including(state: 'CHANGES_REQUESTED', body: a_string_including(request)))
  security_requests = Abgleich.openai.requests.count { |payload| payload.fetch('model') == 'test-security' }
  expect(security_requests).to eq(2), 'expected security to remain queued until code published'
  release.close

  if pending.any?
    wait_for_requested_review('security', pending.last)
    expect(Abgleich.deliver_comment(@comment_event).code).to eq(204), 'expected redelivery to accept the missing security review'
  end
ensure
  release.close unless release.closed?
end

When('GitHub redelivers the fresh aggregate request after the shared code audit finds blockers') do
  Abgleich.openai.pause_responses
  pending = Array.new(4) { |index| queue_branch_review('security', "queued-security-review-#{index}") }
  Abgleich.github.change_summary_state('head changed', revision: 'c' * 40)
  Abgleich.openai.mode = 'review inline findings'
  code_event = queue_review('code')
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab review')
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(503), 'expected security to have no room on the first delivery'

  Abgleich.openai.resume_responses
  code = wait_for_requested_review('code', code_event)
  expect(code.fetch(:state)).to eq('CHANGES_REQUESTED')
  wait_for_requested_review('security', pending.last)
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(204), 'expected redelivery to accept the missing security review'
ensure
  Abgleich.openai.resume_responses
end

When('the maintainer requests all reviews and then a fresh code audit on new changes while the code reviewer is busy') do
  Abgleich.github.change_summary_state('head changed', revision: 'e' * 40)
  Abgleich.openai.mode = 'review no findings'
  Abgleich.openai.pause_responses
  before = Abgleich.openai.requests.length
  queue_branch_review('code', 'busy-code-review')
  wait_for { Abgleich.openai.requests.length }.to eq(before + 1), 'expected the code reviewer to be busy'

  aggregate = Abgleich.github.add_comment('contribution', body: '/ab review')
  expect(Abgleich.deliver_comment(aggregate).code).to eq(204)
  @comment_event = queue_review('code')
ensure
  Abgleich.openai.resume_responses
end

When('a maintainer requests all reviews while GitHub authorization is slow') do
  Nonnative.start
  Abgleich.github.fail_with('slow review authorization')
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab review')
  response = Abgleich.deliver_comment(@comment_event)
  expect(response.code).to eq(204), 'expected all reviews to be accepted within the webhook deadline'
ensure
  Abgleich.github.fail_with(nil)
end

When('maintainers request reviews while status and another review request are in progress') do
  @review_deliveries = all_review_deliveries
  status = Abgleich.github.add_comment('contribution', body: '/ab status')
  first_review = Abgleich.github.add_comment('contribution', body: '/ab review')
  Nonnative.start

  while_webhooks_wait_for_github([status, [:comment, status.fetch(:comment).fetch('id')]],
                                 [first_review, [:discussion, first_review.fetch(:issue).fetch(:number)]]) do
    @review_deliveries.each do |branch, _kinds, event|
      expect(Abgleich.deliver_comment(event).code).to eq(204), "expected the review request for #{branch} to be accepted during the overlap"
    end
  end

  expect(Abgleich.github.comment_reactions(status.fetch(:comment).fetch('id'))).to eq(%w[eyes +1])
  @review_deliveries.unshift(['contribution', %w[code security test], first_review])
end

When('two review requests are waiting for GitHub and maintainers submit more commands') do
  @review_deliveries = all_review_deliveries
  pending, competing = @review_deliveries.partition { |command, _kinds, _event| %w[review codereview].include?(command) }
  paused = pending.map { |_command, _kinds, event| [event, [:discussion, event.fetch(:issue).fetch(:number)]] }
  status = Abgleich.github.add_comment('contribution', body: '/ab status')
  Nonnative.start

  while_webhooks_wait_for_github(*paused) do
    competing.each do |command, _kinds, event|
      response = Abgleich.deliver_comment(event)
      expect(response.code).to eq(503), "expected /ab #{command} to be declined while both review slots are occupied"
      paths = Abgleich.github.request_paths_for(response.headers.fetch(:request_id))
      expect(paths).to be_empty, "expected rejected /ab #{command} to make no GitHub calls"
      expect(Abgleich.github.comment_reactions(event.fetch(:comment).fetch('id'))).to be_empty, "expected no feedback for /ab #{command}"
    end
    expect(Abgleich.deliver_comment(status).code).to eq(204), 'expected status to be available during review overload'
    expect(Abgleich.github.comment_reactions(status.fetch(:comment).fetch('id'))).to eq(%w[eyes +1])
  end

  competing.each do |command, _kinds, event|
    response = Abgleich.deliver_comment(event)
    expect(response.code).to eq(204), "expected /ab #{command} to be accepted after the review slots reopened"
    paths = Abgleich.github.request_paths_for(response.headers.fetch(:request_id))
    expect(paths).to include("/app/installations/#{Abgleich::INSTALLATION_ID}"), "expected installation validation for /ab #{command}"
  end
end

Then('every requested review should be published') do
  @review_deliveries.each do |branch, kinds, event|
    comment_id = event.fetch(:comment).fetch('id')
    expect(Abgleich.github.comment_reactions(comment_id)).to eq(%w[eyes +1]), "expected acceptance feedback for #{branch}"
    pull = Abgleich.github.pull_state(branch)
    kinds.each do |kind|
      body = wait_for_requested_review(kind, event).fetch(:body)
      expect(body).to include(pull.dig(:head, :sha), pull.dig(:base, :sha))
    end
  end
end

Then('the aggregate should verify the fixes without reopening completed reviews') do
  expect(@verification.fetch(:body)).to include('**Assessment:** Fixes verified.')
  %w[code security].each { |kind| expect_review_check(kind) }
  expect(reviews_for('code').length).to eq(2)
  expect(reviews_for('security').length).to eq(1)
  expect(Abgleich.github.comment_reactions(@comment_event.fetch(:comment).fetch('id'))).to eq(%w[eyes +1])
end

Then('the new revisions should receive both requested reviews') do
  pull = Abgleich.github.pull_state('contribution')
  %w[code security].each do |kind|
    review = wait_for_requested_review(kind, @comment_event)
    expect(review.fetch(:body)).to include(pull.dig(:head, :sha), pull.dig(:base, :sha))
  end
end

Then('the security audit should cover the new revisions without repeating the code audit') do
  review = wait_for_requested_review('security', @comment_event)
  pull = Abgleich.github.pull_state('contribution')
  head = pull.dig(:head, :sha)
  expect(review.fetch(:body)).to include(head, pull.dig(:base, :sha))
  expect(reviews_for('code').count { |result| result[:commit_id] == head }).to eq(1)
end

Then('the new revisions should receive a full code audit for the individual request') do
  review = wait_for_requested_review('code', @comment_event)
  pull = Abgleich.github.pull_state('contribution')
  expect(review.fetch(:body)).to include('**Assessment:** No findings.', pull.dig(:head, :sha), pull.dig(:base, :sha))
  expect(review.fetch(:body)).not_to include('Verification of earlier blockers')
end

Then('each configured review should have exactly one result') do
  %w[code security].each do |kind|
    expect_review_check(kind)
    expect(reviews_for(kind).length).to eq(1), "expected one #{kind} result across individual and aggregate requests"
  end
end

Then('the security review should complete after the active reviews finish') do
  Abgleich.openai.resume_responses
  wait_for_requested_review('security', @comment_event)
  wait_for { reviews_for('code').length }.to eq(4), 'expected every earlier accepted code review to finish'
  expect_review_check('code')
  request = "#issuecomment-#{@comment_event.fetch(:comment).fetch('id')}"
  expect(reviews_for('code')).not_to include(a_hash_including(body: a_string_including(request)))
end

def backdate_review(event)
  earlier = Time.iso8601(event.fetch(:comment).fetch('created_at')) - 1
  Abgleich.github.change_native_review(:submitted_at, earlier.iso8601)
end
