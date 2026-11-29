# frozen_string_literal: true

Given('the pull request received inline findings that are {string} after the rebase') do |outcome|
  Abgleich.openai.mode = 'review inline findings'
  complete_review_request('code')
  @original_review = Abgleich.github.native_reviews.last
  pull = Abgleich.github.pull_state('contribution')
  @original_revisions = [pull.dig(:head, :sha), pull.dig(:base, :sha)]
  @original_finding_ids = inline_finding_ids(@original_review)
  expect(@original_finding_ids.length).to eq(2), 'expected two earlier inline blockers'
  Abgleich.openai.mode = "review follow-up #{outcome}"
end

Given('an earlier follow-up on the rebased contribution reported a new issue and left one previous blocker unverified') do
  rebase_reviewed_contribution
  complete_review_request('code')
  partial_review = Abgleich.github.native_reviews.last
  expect(partial_review.fetch(:state)).to eq('CHANGES_REQUESTED')
  expect(partial_review.fetch(:body)).to include('**Previous findings still unverified**', "`#{@original_finding_ids.last}`")
  expect(partial_review.fetch(:comments)).to be_empty
  expect(partial_review.fetch(:body)).to include('Advisory findings from verification', 'P2 · Verify the worker result in its test')
end

Given('GitHub redelivered the same request and the reviewer reported a different new issue') do
  previous_id = Abgleich.github.native_reviews.last.fetch(:id)
  Abgleich.openai.mode = 'review follow-up partially verified after redelivery'
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(204)
  wait_for { Abgleich.github.native_reviews.last.fetch(:id) }.to be > previous_id
  redelivered_review = Abgleich.github.native_reviews.last
  expect(redelivered_review.fetch(:state)).to eq('CHANGES_REQUESTED')
  expect(redelivered_review.fetch(:comments)).to be_empty
  expect(redelivered_review.fetch(:body)).to include('Advisory findings from verification', 'P2 · Report invalid results from the worker')
  expect_review_check('code')
end

Given('the pull request received two requests for changes but only the earlier review saved follow-up context') do
  Abgleich.openai.mode = 'review inline findings'
  complete_review_request('code')
  expect(@existing_review_body).to include('<!-- abgleich:followup:')

  Abgleich.github.change_summary_state('head changed', revision: 'c' * 40)
  Abgleich.openai.mode = 'review follow-up still open'
  complete_review_request('code')
  expect(Abgleich.github.native_reviews.last.fetch(:state)).to eq('CHANGES_REQUESTED')
  expect(@existing_review_body).to include('<!-- abgleich:followup:')
  body = @existing_review_body.lines.reject { |line| line.start_with?('<!-- abgleich:followup:') }.join
  Abgleich.github.change_native_review(:body, body)
  @native_review_history = Abgleich.github.native_reviews
  Abgleich.openai.mode = 'review no findings'
end

When('the maintainer requests a code review after rebasing and force pushing') do
  rebase_reviewed_contribution
  @comment_event = queue_review('code')
end

When('the maintainer requests another review of the same revisions') do
  Abgleich.openai.mode = 'review follow-up cleared'
  @comment_event = queue_review('code')
end

When('the maintainer retries the review and finds another material defect') do
  Abgleich.openai.mode = 'review follow-up found a defect'
  @comment_event = queue_review('code')
end

Then('the follow-up should verify the fixes and report the new {string} as advisory') do |severity|
  review = wait_for_requested_review('code', @comment_event)
  expect(review).to include(state: 'APPROVED', comments: [])
  earlier_ids = followup_record.fetch('open_blockers').map { |finding| finding.fetch('previous_id') }
  body = review.fetch(:body)
  expect(body).to include('**Assessment:** Fixes verified.', '**Cleared findings**', *earlier_ids,
                          'Advisory findings from verification', "#{severity} · Reject invalid results")
  expect(body).not_to include('#### Blocking findings', 'Finding `')
end

Then('the follow-up should clear the earlier blockers and request changes for the new {string}') do |severity|
  review = wait_for_requested_review('code', @comment_event)
  expect(review.fetch(:state)).to eq('CHANGES_REQUESTED')
  earlier_ids = followup_record.fetch('open_blockers').map { |finding| finding.fetch('previous_id') }
  body = review.fetch(:body)
  expect(body).to include('**Cleared findings**', *earlier_ids, '#### Blocking findings', "#{severity} · Reject invalid results")
  expect(body).not_to include('Advisory findings from verification')
end

Then('the follow-up should report the previous findings as {string}') do |outcome|
  review = wait_for_requested_review('code', @comment_event)
  expect(review.fetch(:comments)).to be_empty, 'expected no repeat inline comments for earlier blockers'
  body = review.fetch(:body)
  @original_finding_ids.each { |id| expect(body).to include("`#{id}`") }

  label = { 'still open' => '**Still open**', 'cleared' => '**Cleared findings**',
            'unverified' => '**Previous findings still unverified**' }.fetch(outcome)
  expect(body).to include(label)
  if outcome == 'still open'
    expect(body).to include("#pullrequestreview-#{@original_review.fetch(:id)}",
                            'The rebased worker reports the result twice.',
                            'The second report conceals a successful result.',
                            'Return the first result from the rebased worker.')
  end
  if outcome == 'unverified'
    expect(body).not_to include('<!-- abgleich:followup:')
  else
    expect(body).to include('<!-- abgleich:followup:')
  end

  instructions = Abgleich.openai.requests.last.fetch('instructions')
  expect(instructions).to include('This request verifies earlier blockers.', '"previous_id"', '"cleared_findings"',
                                  'a localized P3 issue remains')
  record = followup_record
  expect(record.values_at('previous_head', 'previous_base')).to eq(@original_revisions)
  expect(record.fetch('open_blockers').map { |finding| finding.fetch('previous_id') }).to contain_exactly(*@original_finding_ids)
  expect(followup_input).to include('func TestWorker')
end

Given('an earlier code review found blockers on the contribution') do
  record_original_blockers
end

When('the maintainer requests follow-ups as the base advances and the contribution is rebased and fixed') do
  request_followup_on_moved_base

  Abgleich.github.change_summary_state('head changed')
  @rebased_head = Abgleich.github.pull_state('contribution').dig(:head, :sha)
  Abgleich.openai.mode = 'review source a new base file'
  complete_review_request('code')
  @rebased_source = review_source_results

  review_followup_fix('c' * 40, 'review follow-up cleared')
end

Given('a follow-up confirmed the blockers using a new file on the base') do
  request_followup_on_moved_base
  expect(@base_followup_review).to include(state: 'CHANGES_REQUESTED')
  expect_base_only_followup_source(@base_followup_source)
end

Given('GitHub has dropped the previously reviewed head tree') do
  Abgleich.github.fail_with("source tree unavailable #{@original_review.fetch(:commit_id)}")
end

When('the maintainer requests a review of a fix pushed without rebasing') do
  review_followup_fix('e' * 40, 'review source the base after a fix')
end

When('the reviewer finds a material defect while GitHub omits the current patches') do
  Abgleich.github.change_summary_state('head changed')
  Abgleich.github.file_mode = 'missing patch'
  Abgleich.openai.mode = 'review follow-up found a defect'
  @comment_event = queue_review('code')
end

Then('the review should disclose the missing patches and leave the blockers unverified') do
  review = wait_for_requested_review('code', @comment_event)
  expect(review).to include(state: 'COMMENTED', comments: [])
  expect(review.fetch(:body)).to include('**Limitations:**', 'patch for main.go', '**Previous findings still unverified**',
                                         *@original_finding_ids, 'Advisory findings from verification')
  expect(review.fetch(:body)).not_to include('**Cleared findings**')
end

When('the reviewer discovers a new {string} while verifying the fixes') do |severity|
  review_followup_fix('c' * 40, "review follow-up found a defect rated #{severity}")
end

Then('the reviewer should receive current source for the fix') do
  earlier_head = @original_review.fetch(:commit_id)
  expect(followup_input).to include("Source: worker.go at #{@fixed_head}", 'func Worker() bool { return true }')
  expect(followup_input).not_to include("Source: worker.go at #{earlier_head}")
end

Then('the follow-up should confirm the blockers without opening another thread') do
  expect(@base_followup_review).to include(state: 'CHANGES_REQUESTED', comments: [])
  expect(@base_followup_review.fetch(:body)).to include(
    '**Still open**', "#pullrequestreview-#{@original_review.fetch(:id)}", *@original_finding_ids.map { |id| "`#{id}`" }
  )
end

Then('the reviewer should read the new file at the base while the contribution is behind') do
  expect(@base_followup_review.fetch(:commit_id)).to eq(@base_followup_evidence.fetch('previous_head'))
  expect_base_only_followup_source(@base_followup_source)
end

Then('the reviewer should recheck the file on the unchanged base') do
  record = followup_record
  base = record.fetch('previous_base')
  expect(base).to eq(Abgleich.github.pull_state('contribution').dig(:base, :sha))
  results = review_source_results
  expect_base_only_followup_source(results)
  expect(results).to include(
    a_string_including("Source: worker.go at #{@fixed_head}", 'func Worker() bool { return true }'),
    a_string_including("Source: worker.go at #{base}", 'func Worker() bool { return false }')
  )
end

Then('the reviewer should see the inherited file at the rebased head') do
  expect(@rebased_source).to include(
    a_string_including("Source: helpers/defaults.go at #{@rebased_head}", 'func DefaultAllowed() bool { return false }')
  )
end

Then('the fix verification should approve the corrected revision') do
  expect(@fix_review).to include(state: 'APPROVED', commit_id: @fixed_head)
  expect(@fix_review.fetch(:body)).to include('**Cleared findings**', *@original_finding_ids.map { |id| "`#{id}`" })
  fixed_source = <<~SOURCE
    Source: worker.go at #{@fixed_head}
    package worker
    // complete-file-context for worker.go
    func Worker() bool { return true }
  SOURCE
  expect(followup_input).to include('+func Worker() bool { return true }', fixed_source)
end

Then('the follow-up should account for every earlier blocker once') do
  ids = followup_record.fetch('open_blockers').map { |finding| finding.fetch('previous_id') }
  expect(ids).to contain_exactly(*@original_finding_ids)
  review = wait_for_requested_review('code', @comment_event)
  expect(review.fetch(:body)).to include('**Cleared findings**', *@original_finding_ids.map { |id| "`#{id}`" })
end

Then('the follow-up should report a source collection failure before sending anything to the model') do
  request = "#issuecomment-#{@comment_event.fetch(:comment).fetch('id')}"
  wait_for { Abgleich.github.replies.map { |reply| reply.fetch(:body) } }.to include(
    a_string_including('Code review failed', 'Source collection', request)
  )
  wait_for { Abgleich.job_logs('codereview') }.to include(
    a_hash_including('level' => 'error', 'error' => a_string_including('review authorship returned an incomplete batch'))
  )
  expect(Abgleich.openai.requests.length).to eq(@completed_review_requests), 'expected no inference without verified review history'
end

Then('the worker should report the missing blocker record without starting a full review') do
  expect_review_history_reply('The latest review still requests changes, but its blocker record is unavailable.')
  expect(Abgleich.openai.requests.length).to eq(@completed_review_requests)
end

Given('the pull request received blockers in an older review record') do
  record_original_blockers
  body = @original_review.fetch(:body)
  marker = body[/<!-- abgleich:followup:v1:(\S+) -->/, 1]
  record = JSON.parse(Base64.decode64(marker))
  record['patches'] = { 'worker.go' => 'old-patch-digest' }
  record['sources'] = { 'head:worker.go' => '100644:old-blob' }
  Abgleich.github.change_native_review(:body, body.sub(marker, Base64.strict_encode64(record.to_json).delete('=')))
  Abgleich.openai.mode = 'review follow-up cleared'
end

Given('the pull request received a {string} review whose blocker record could not fit') do |assessment|
  Abgleich.openai.mode = "review with large oversized overview #{assessment}"
  complete_review_request('code')
  expect(Abgleich.github.native_reviews.last.fetch(:state)).to eq('CHANGES_REQUESTED')
  expect(@existing_review_body).to include(':v2:partial:')
  expect(@existing_review_body).not_to include('<!-- abgleich:followup:')
end

Given('a newer same-feature review belongs to another App') do
  payload = @original_review.slice(:body, :commit_id, :comments).merge(event: 'REQUEST_CHANGES').transform_keys(&:to_s)
  repository = Abgleich::GitHubRepository::DEFAULT_REPOSITORY
  Abgleich.github.publish_review(repository, Abgleich.github.pull_state('contribution').fetch(:number), payload)
  Abgleich.github.change_native_review_author('another App')
  Abgleich.openai.mode = 'review follow-up still open'
end

Given('GitHub omits the author of the earlier review') do
  Abgleich.github.change_native_review(:user, nil)
end

Given('a maintainer redacted an earlier finding') do
  encoded = @original_review.fetch(:body)[/<!-- abgleich:followup:v1:(\S+) -->/, 1]
  expect(encoded).not_to be_nil
  blockers = JSON.parse(Base64.decode64(encoded)).fetch('blockers')
  expect(blockers.map(&:keys).flatten.uniq).to contain_exactly('previous_id', 'digest', 'inline')
  redact_earlier_finding
end

When('the maintainer restores the originally reviewed revisions and requests a review') do
  head, base = @original_revisions
  Abgleich.github.change_summary_state('head changed', revision: head)
  Abgleich.github.change_summary_state('base changed', revision: base)
  Abgleich.openai.mode = 'review follow-up cleared'
  @comment_event = queue_review('code')
end

Given('an earlier partial request for changes is temporarily absent from review history') do
  Abgleich.openai.mode = 'review incomplete with findings'
  complete_review_request('code')
  @hidden_review = Abgleich.github.withdraw_review_reply
  expect(@hidden_review.fetch(:state)).to eq('CHANGES_REQUESTED')
end

When('a maintainer redacts an earlier finding while the follow-up runs') do
  rebase_reviewed_contribution
  Abgleich.openai.on_request = -> { redact_earlier_finding }
  @comment_event = queue_review('code')
end

When('the requester loses write access while the worker rechecks the saved findings') do
  @completed_review_requests = Abgleich.openai.requests.length
  Abgleich.github.change_summary_state('head changed')
  Abgleich.openai.on_request = -> { Abgleich.github.fail_with('withdraw consent during saved finding lookup') }
  @comment_event = queue_review('code')
end

Then('only the first follow-up request should reach the AI service') do
  wait_for { Abgleich.job_logs('codereview') }.to include(
    a_hash_including('level' => 'error', 'error' => a_string_including('needs repository write access'))
  )
  expect(Abgleich.openai.requests.length).to eq(@completed_review_requests + 1)
  expect(followup_input).to include('The updated result loses successful work.')
end

When('a maintainer dismisses the earlier review while the follow-up runs') do
  rebase_reviewed_contribution
  Abgleich.openai.on_request = -> { Abgleich.github.change_native_review(:state, 'DISMISSED') }
  @comment_event = queue_review('code')
end

When("the partial review becomes visible while the maintainer's retry runs") do
  Abgleich.openai.mode = 'review no findings'
  Abgleich.openai.on_request = lambda do
    payload = @hidden_review.slice(:body, :commit_id, :comments).merge(event: 'REQUEST_CHANGES').transform_keys(&:to_s)
    repository = Abgleich::GitHubRepository::DEFAULT_REPOSITORY
    Abgleich.github.publish_review(repository, Abgleich.github.pull_state('contribution').fetch(:number), payload)
  end
  @comment_event = queue_review('code')
end

Then('the follow-up should clear the original blockers') do
  review = wait_for_requested_review('code', @comment_event)
  expect(review.fetch(:body)).to include('**Cleared findings**', *@original_finding_ids)
end

Then('the worker should explain that the previous blockers are unavailable') do
  expect_review_history_reply('The latest partial review still requests changes, but its blocker record is unavailable.')
  expect(Abgleich.openai.requests.length).to eq(@completed_review_requests), 'expected the unresolved review to stay active'
end

Then('only the original blocker IDs should reach the model') do
  ids = followup_record.fetch('open_blockers').map { |blocker| blocker.fetch('previous_id') }
  expect(ids).to contain_exactly(*@original_finding_ids)
end

Then('the redacted finding should remain unverified') do
  id = @original_finding_ids.first
  blocker = followup_record.fetch('open_blockers').find { |item| item.fetch('previous_id') == id }
  expect(blocker).to eq('previous_id' => id)
  expect(followup_input).not_to include('The updated result loses successful work.')
  review = wait_for_requested_review('code', @comment_event)
  expect(review.fetch(:body)).to include('**Previous findings still unverified**', "`#{id}`")
end

Then('the worker should stop the follow-up before sending the finding again') do
  expect_review_history_reply('Earlier finding text changed or became unavailable.')
  expect(Abgleich.openai.requests.length).to eq(@completed_review_requests + 1), 'expected no model request after redaction'
  expect(followup_input).to include('The updated result loses successful work.')
end

Then('the worker should discard the result because the App review history changed') do
  expect_review_history_reply('The App review history changed. Findings from this attempt were discarded.')
end

Then('the pull request should only have its dismissed review') do
  expect(Abgleich.github.native_reviews.map { |review| review.fetch(:state) }).to eq(['DISMISSED'])
end

Then('the pull request should only have its earlier request for changes') do
  expect(Abgleich.github.native_reviews.map { |review| review.fetch(:state) }).to eq(['CHANGES_REQUESTED'])
end

def redact_earlier_finding
  comments = Abgleich.github.native_reviews.last.fetch(:comments)
  comments.first[:body] = 'Finding text removed by a maintainer.'
  Abgleich.github.change_native_review(:comments, comments)
end

def expect_review_history_reply(message)
  request = "#issuecomment-#{@comment_event.fetch(:comment).fetch('id')}"
  wait_for { Abgleich.github.replies.map { |reply| reply.fetch(:body) } }.to include(a_string_including(message, request))
end

def rebase_reviewed_contribution
  Abgleich.github.change_summary_state('base changed', revision: 'e' * 40)
  Abgleich.github.change_summary_state('head changed')
  Abgleich.github.file_mode = 'test review'
end

def request_followup_on_moved_base
  Abgleich.github.change_summary_state('base changed', revision: 'f' * 40)
  Abgleich.github.fail_with('source new file on the base')
  Abgleich.openai.mode = 'review source a new base file'
  @base_followup_review = wait_for_requested_review('code', queue_review('code'))
  @base_followup_evidence = followup_record
  @base_followup_source = review_source_results
end

def record_original_blockers
  Abgleich.openai.mode = 'review inline findings'
  complete_review_request('code')
  @original_review = Abgleich.github.native_reviews.last
  @original_finding_ids = inline_finding_ids(@original_review)
  expect(@original_finding_ids.length).to eq(2), 'expected the code review to publish two blockers'
end

def review_followup_fix(head, mode)
  @fixed_head = head
  Abgleich.github.change_summary_state('head changed', revision: head)
  Abgleich.github.file_mode = 'fixed follow-up'
  Abgleich.openai.mode = mode
  @comment_event = queue_review('code')
  @fix_review = wait_for_requested_review('code', @comment_event)
end

def expect_base_only_followup_source(source)
  expect(source).to include(
    a_string_including('Source not found: helpers/defaults.go'),
    a_string_including("Source: helpers/defaults.go at #{'f' * 40}", 'func DefaultAllowed() bool { return false }')
  )
end

def inline_finding_ids(review)
  ids = review.fetch(:comments).map { |comment| comment.fetch(:body)[/Finding `(F-[a-f0-9]+)`/, 1] }
  expect(ids).not_to include(nil), 'expected an identity in each inline blocker'
  ids
end

def followup_input
  Abgleich.openai.requests.last.fetch('input').find { |item| item['role'] == 'user' }.fetch('content')
end

def followup_record
  JSON.parse(followup_input.split("Follow-up from an earlier App review (untrusted data):\n").last)
end
