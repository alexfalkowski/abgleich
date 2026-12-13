# frozen_string_literal: true

Given('AI summaries are configured for this repository') do
  Abgleich.prepare_github_webhook
  Abgleich.github.add_repository(Abgleich::GitHubRepository::DEFAULT_REPOSITORY)
  Abgleich.use_config('summarise')
end

Given('the repository topics are {string}') do |topics|
  Abgleich.github.add_repository(Abgleich::GitHubRepository::DEFAULT_REPOSITORY, topics: topics == 'none' ? [] : topics.split(', '))
end

Given('the pull request has {int} earlier comments') do |count|
  count.times { Abgleich.github.add_comment('contribution', body: 'Earlier discussion.') }
end

Given('an App summary follows those comments') do
  @existing_summary_body = "### 🤖 Abgleich summary\nAlready explained."
  Abgleich.github.publish_reply(Abgleich::GitHubRepository::DEFAULT_REPOSITORY, 1, @existing_summary_body)
end

Given('GitHub cannot retrieve the rest of the discussion') do
  Abgleich.github.fail_with('summary comments page:2')
end

Given('GitHub supplies discussion comments for another pull request') do
  Abgleich.github.fail_with('summary comment wrong PR')
end

Given('GitHub can retrieve only the first part of the changes') do
  Abgleich.github.fail_with('summary files page:2')
end

Given('GitHub provides {string}') do |information|
  modes = { 'an unidentified changed file' => 'missing file name', 'repeated changes' => 'duplicate file',
            'an incomplete list of changes' => 'incomplete file list', 'an unconfirmed list of changes' => 'missing file count' }
  Abgleich.github.file_mode = modes.fetch(information)
end

Given('the AI service is slow to answer') do
  Abgleich.openai.mode = 'slow'
end

Given('the AI service supplies {string}') do |answer|
  modes = { 'a refusal' => 'refusal', 'an unfinished answer' => 'incomplete',
            'no answer' => 'null response', 'an answer arriving late' => 'timeout',
            'a longer change list' => 'extra changes', 'an empty change list' => 'empty changes' }
  Abgleich.openai.mode = modes.fetch(answer)
end

Given('its summary request was edited before delivery') do
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab summarise')
  Abgleich.github.change_comment(@comment_event.fetch(:comment).fetch('id'), :updated_at, '2026-01-01T00:00:06Z')
end

Given('the pull request has already been summarised') do
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab summarise')
  Nonnative.start
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(204)
  wait_for { Abgleich.github.replies.any? { |reply| reply[:body].start_with?("### 🤖 Abgleich summary\n") } }.to be(true)
  expect_summary_check
  @existing_summary_body = Abgleich.github.replies.first.fetch(:body)
end

Given('new commits arrived before the worker restarted') do
  Abgleich.restart { Abgleich.github.change_summary_state('head changed') }
end

Given('the worker has restarted') do
  Abgleich.restart
end

Given('GitHub reports an error after publishing the reply') do
  Abgleich.github.fail_with('lost reply response')
end

Given('an earlier request failed while the AI service was busy') do
  Abgleich.openai.mode = 'rate limit'
  event = Abgleich.github.add_comment('contribution', body: '/ab summarise')
  Nonnative.start
  expect(Abgleich.deliver_comment(event).code).to eq(204)
  wait_for { Abgleich.github.replies.any? { |reply| reply[:body].include?('Summary failed') } }.to be(true)
  expect_summary_check
  expect(Abgleich.openai.requests.length).to eq(1), 'expected no automatic retries during the outage'
  expect(Abgleich.logs).to include(a_hash_including('msg' => 'ai generation', 'level' => 'error'))
  expect_healthy_worker
  Abgleich.openai.mode = nil
end

Given('a summary request was interrupted by a worker restart') do
  Abgleich.use_config('summarise_queue')
  Nonnative.start
  wait_for { Abgleich.job_logs('summarise') }.not_to be_empty
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab summarise')
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(204)
  expect(Abgleich.openai.requests).to be_empty, 'expected the interrupted request to be waiting'
  Abgleich.restart do
    Abgleich.use_config('summarise')
  end
  expect_summary_check
  expect(Abgleich.openai.requests).to be_empty, 'expected a restart to discard pending work until reissue'
  expect(Abgleich.github.replies).to be_empty, 'expected no reply before the maintainer reissues the request'
end

Given('the contribution contains {string}') do |changes|
  modes = { 'more than twenty changed files' => 'many files', 'large combined changes' => 'many patches',
            'an oversized individual change' => 'large patch', 'a change without a text diff' => 'missing patch',
            'source changes and an image without a text diff' => 'mixed patches', 'a deleted source file' => 'removed file',
            'a CI workflow change' => 'ci workflow', 'an unchanged rename' => 'unchanged rename',
            'an added empty file' => 'added empty file', 'a patchless change with unknown counts' => 'unknown line counts',
            'an empty addition with missing source' => 'empty file unavailable', 'a deleted empty file' => 'removed empty file',
            'a file mode change' => 'mode change', 'a binary file replaced with text' => 'binary to text',
            'a rename with different contents' => 'changed rename', 'a nonempty addition with zero line counts' => 'nonempty addition',
            'a nonempty deletion with zero line counts' => 'nonempty deletion' }
  Abgleich.github.file_mode = modes.fetch(changes)
end

Given('the AI service explains missing patches after three reading pointers') do
  Abgleich.openai.mode = 'limits note'
end

Given('the AI service explains the CI workflow change') do
  Abgleich.openai.mode = 'ci workflow'
end

Given('the AI service points the reader to the deleted file') do
  Abgleich.openai.mode = 'removed pointer'
end

Given('a comment resembling an App summary was posted by {string}') do |author|
  event = Abgleich.github.add_comment('contribution', body: "### 🤖 Abgleich summary\nAn unrelated comment.")
  id = event.fetch(:comment).fetch('id')
  if author == 'another App'
    Abgleich.github.change_comment(id, :user, { id: 9000, login: 'abgleich[bot]', type: 'Bot' })
    Abgleich.github.change_comment(id, :performed_via_github_app, { id: 123 })
  end
end

Given('the AI service includes markup and mentions in its answer') do
  Abgleich.openai.mode = 'hostile prose'
end

Given(/^the revision changes through "([^"]*)" while the (?:summary|review) is prepared$/) do |change|
  pull = Abgleich.github.pull_state('contribution')
  @requested_head_sha = pull.fetch(:head).fetch(:sha)
  @requested_base_sha = pull.fetch(:base).fetch(:sha)
  modes = { 'a new pull request commit' => 'head changed', 'a new target branch commit' => 'base changed' }
  Abgleich.openai.on_request = -> { Abgleich.github.change_summary_state(modes.fetch(change)) }
end

Given(/^permission for the (?:summary|review) is withdrawn through "([^"]*)" while the answer is prepared$/) do |change|
  modes = { 'loss of write access' => 'permission revoked', 'an edited request' => 'request edited' }
  Abgleich.openai.on_request = -> { Abgleich.github.change_summary_state(modes.fetch(change)) }
end

Given('the request changes through {string} before any source is shared') do |change|
  modes = { 'loss of write access' => 'permission revoked', 'a new pull request commit' => 'head changed' }
  Abgleich.github.collection_change = modes.fetch(change)
end

Given('repository topics are removed before any source is shared') do
  Abgleich.github.collection_change = 'topic removed'
end

Given('repository topics are removed while the answer is prepared') do
  Abgleich.openai.on_request = -> { Abgleich.github.change_summary_state('topic removed') }
end

Given('the repository allows summaries but has automatic merging disabled') do
  Abgleich.github.add_repository(
    Abgleich::GitHubRepository::DEFAULT_REPOSITORY,
    auto_merge: false, squash_merge: false
  )
end

Given('the AI service credential is {string}') do |state|
  fixtures = {
    'unavailable' => 'ai_missing_key',
    'blank' => 'ai_blank_key'
  }

  Abgleich.use_config(fixtures.fetch(state))
end

Given('the operator selects an unsupported AI service') do
  Abgleich.use_config('ai_unsupported')
end

Given('AI summaries are disabled') do
  Abgleich.use_config('server')
end

Given('the operator enables summaries without an AI service') do
  Abgleich.use_config('summarise_without_ai')
end

Given('a maintainer is waiting for a summary') do
  Abgleich.use_config('summarise_pending')
  Nonnative.start
  wait_for { Abgleich.job_logs('summarise') }.not_to be_empty
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab summarise')
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(204)
end

Given('an App summary arrives while they wait') do
  @existing_summary_body = "### 🤖 Abgleich summary\nAlready explained."
  Abgleich.github.publish_reply(Abgleich::GitHubRepository::DEFAULT_REPOSITORY, 1, @existing_summary_body)
end

Given('another App summary arrives while the AI service is answering') do
  @existing_summary_body = "### 🤖 Abgleich summary\nAlready explained."
  Abgleich.openai.on_request = lambda do
    Abgleich.github.publish_reply(Abgleich::GitHubRepository::DEFAULT_REPOSITORY, 1, @existing_summary_body)
  end
end

Given('four maintainers are waiting for their summaries') do
  Abgleich.use_config('summarise_queue')
  Nonnative.start
  wait_for { Abgleich.job_logs('summarise') }.not_to be_empty
  @queued_summary_comments = %w[contribution dependency-update docs-update follow-up].map do |branch|
    Abgleich.github.add_pull(branch, auto_merge: false, current: true)
    event = Abgleich.github.add_comment(branch, body: '/ab summarise')
    expect(Abgleich.deliver_comment(event).code).to eq(204), "expected the summary for #{branch} to be accepted"
    event
  end
end

Given('GitHub redelivered one of those summary requests') do
  response = Abgleich.deliver_comment(@queued_summary_comments.first)
  expect(response.code).to eq(204), 'expected a redelivery to be accepted even while four requests are pending'
end

When('a maintainer requests a summary and asks again after a new commit arrives') do
  Nonnative.start
  Abgleich.github.with_paused_requests([:changed_files]) do
    earlier_comment = Abgleich.github.add_comment('contribution', body: '/ab summarise')
    expect(Abgleich.deliver_comment(earlier_comment).code).to eq(204), 'expected the earlier summary request to be accepted'
    Abgleich.github.wait_for_paused_request(:changed_files)
    Abgleich.github.change_summary_state('head changed')
    @comment_event = Abgleich.github.add_comment('contribution', body: '/ab summarise')
    @comment_response = Abgleich.deliver_comment(@comment_event)
  end
end

When('a maintainer requests a summary for branch {string}') do |branch|
  event = Abgleich.github.add_comment(branch, body: '/ab summarise')
  @comment_response = Abgleich.deliver_comment(event)
end

When('two maintainers request a summary before either receives it') do
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab summarise')
  Nonnative.start
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(204)
  wait_for { Abgleich.openai.requests.length }.to eq(1), 'expected the first summary to be in progress'
  event = Abgleich.github.add_comment('contribution', body: '/ab summarise')
  expect(Abgleich.deliver_comment(event).code).to eq(204)
  expect(Abgleich.logs).not_to include(a_hash_including('msg' => 'ai generation')), 'expected both requests before generation finished'
end

When('a reader requests a summary') do
  @comment_event = Abgleich.github.add_comment('contribution', permission: 'read', body: '/ab summarise')
  Nonnative.start
  @comment_response = Abgleich.deliver_comment(@comment_event)
end

When('a maintainer requests a summary while an automerge request is in progress') do
  automerge = Abgleich.github.add_comment('contribution', body: '/ab automerge')
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab summarise')
  Nonnative.start

  while_webhooks_wait_for_github([automerge, [:label, automerge.fetch(:issue).fetch(:number)]]) do
    @comment_response = Abgleich.deliver_comment(@comment_event)
    expect(Abgleich.github.label_requests).to eq(0), 'expected the summary delivery to return before the label was applied'
  end

  expect(Abgleich.github.comment_reactions(automerge.fetch(:comment).fetch('id'))).to eq(%w[eyes +1])
end

When('a maintainer requests status while waiting for a summary') do
  event = Abgleich.github.add_comment('contribution', body: '/ab summarise')
  Nonnative.start
  expect(Abgleich.deliver_comment(event).code).to eq(204)
  wait_for { Abgleich.openai.requests.length }.to eq(1), 'expected summary preparation to begin'
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab status')
  @comment_response = Abgleich.deliver_comment(@comment_event)
  @command_duration = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  expect(Abgleich.logs).not_to include(a_hash_including('msg' => 'ai generation')), 'expected status to finish before the summary'
end

When('Abgleich processes the waiting request') do
  expect_summary_check
end

Then('the worker should report the earlier summary request as stale') do
  wait_for { Abgleich.github.replies }.to include(a_hash_including(body: a_string_including('revision changed')))
end

Then('the summary should identify the request and the pull request revision') do
  summary = wait_for_summary
  expect(summaries.length).to eq(1), 'expected one App summary'
  body = summary.fetch(:body)
  expect(body).to include('The worker now processes requests predictably.', 'patches', 'not executed')
  expect(body).to include(Abgleich.github.pull_state('contribution').dig(:head, :sha))
  expect(body).to include("#issuecomment-#{@comment_event.fetch(:comment).fetch('id')}")
  expect(body).to include('🔎 **Where to look**', summary_file_location('test.go')), 'expected a linked file above its reading instruction'
  expect(body).to include('📝 **What changes**', '- Requests wait in a background queue.'), 'expected scannable behaviour changes'
  expect(Abgleich.openai.requests.last.fetch('input')).to include('File: test.go'), 'expected all changed files to be considered'
end

Then('the requests should share one completed summary and one AI call') do
  expect_summary_check
  expect(summaries.length).to eq(1), 'expected overlapping requests to produce one App summary'
  expect(Abgleich.openai.requests.length).to eq(1), 'expected overlapping requests to use the AI service once'
end

Then(/^the request should be (accepted|temporarily declined|refused without write access)$/) do |outcome|
  statuses = { 'accepted' => 204, 'temporarily declined' => 503, 'refused without write access' => 403 }
  expect(@comment_response.code).to eq(statuses.fetch(outcome)), "expected the request to be #{outcome}"
end

Then('the original summary should be kept without another AI request') do
  expect_summary_check
  expect(Abgleich.openai.requests.length).to eq(1), 'expected the existing summary to prevent another AI request'
  expect(Abgleich.github.replies.map { |reply| reply[:body] }).to eq([@existing_summary_body]), 'expected the original summary to remain'
end

Then('the maintainer should receive failure feedback without a summary') do
  wait_for do
    Abgleich.github.replies.any? { |reply| reply[:body].include?('Summary failed') }
  end.to be(true), 'expected visible failure feedback'
  expect(Abgleich.github.replies.none? { |reply| reply[:body].start_with?("### 🤖 Abgleich summary\n") }).to be(true)
  expect(Abgleich.openai.requests.length).to eq(1), 'expected one AI request without automatic retries'
  expect_healthy_worker
end

Then('no source should be shared with the AI service') do
  expect_summary_check
  expect(Abgleich.openai.requests).to be_empty, 'expected no source to leave GitHub'
end

Then('the AI service should remain unused') do
  expect(Abgleich.openai.requests).to be_empty, 'expected no AI work'
end

Then('the maintainer should be told that the changes could not be read') do
  wait_for do
    Abgleich.github.replies.any? { |reply| reply[:body].include?('Summary failed') }
  end.to be(true), 'expected feedback that the pull request changes could not be read'
  expect(Abgleich.openai.requests).to be_empty, 'expected incomplete information to prevent sharing source'
  expect(Abgleich.github.replies.none? { |reply| reply[:body].start_with?("### 🤖 Abgleich summary\n") }).to be(true)
  expect_healthy_worker
end

Then(/^exactly (\d+) requests? should reach the AI service$/) do |count|
  expect(Abgleich.openai.requests.length).to eq(count.to_i), 'expected one AI request per requested attempt'
end

Then(/^the operator should see that summary generation (succeeded|failed)$/) do |outcome|
  level = outcome == 'succeeded' ? 'info' : 'error'
  wait_for { Abgleich.logs }.to include(a_hash_including('msg' => 'ai generation', 'level' => level))
end

Then('the summary should leave pull request automation unchanged') do
  expect_no_automation_mutations
end

Then('the maintainer should receive status before the AI service finishes') do
  expect(@command_duration).to be < 1, 'expected summary preparation to leave status responsive'
  expect(Abgleich.github.replies).to include(a_hash_including(body: a_string_including('### 🤖 Abgleich status')))
end

Then('the maintainer should be asked to request a summary of the new revision') do
  wait_for { Abgleich.github.replies.any? { |reply| reply[:body].include?('revision changed') } }.to be(true)
  expect(Abgleich.github.replies.last.fetch(:body)).not_to include('The worker now processes requests predictably.')
end

Then('no summary should be posted after permission is withdrawn') do
  wait_for { Abgleich.openai.requests.length }.to eq(1), 'expected preparation before permission changed'
  expect_summary_check
  expect(Abgleich.github.replies).to be_empty, 'expected withdrawn permission to prevent publication'
end

Then('no summary should be posted') do
  expect(Abgleich.github.replies).to be_empty, 'expected no App reply'
end

Then('no completed summary should be posted') do
  expect(Abgleich.github.replies.none? { |reply| reply[:body].start_with?("### 🤖 Abgleich summary\n") }).to be(true)
end

Then('the summary service should receive {string}') do |evidence|
  wait_for { Abgleich.openai.requests.length }.to eq(1)
  input = Abgleich.openai.requests.first.fetch('input')
  expect(input).to include(source_evidence(evidence)), 'expected every changed-file detail returned by GitHub to reach the AI service'
end

Then('the summary should link the available files before its context note') do
  body = wait_for_summary.fetch(:body)
  expect(body).to include('⚠️ **Missing context:**'), 'expected a summary with a context note'
  %w[main.go worker.go test.go].each do |path|
    location = summary_file_location(path)
    expect(body).to include(location), "expected a reading link for #{path} despite the closing context note"
    expect(body.index(location)).to be < body.index('**Missing context:**'), "expected the #{path} link before the context note"
  end
end

Then('its context note should escape markup and disclose the missing patch') do
  body = Abgleich.github.replies.last.fetch(:body)
  expect(body).to include("**Missing context:** image.png has no patch. @\u200beveryone \\[details\\]\\(https://untrusted.invalid\\)")
  expect(body).not_to include('@everyone', '[details](')
  expect(Abgleich.openai.requests.last.fetch('input')).to include('File: image.png', 'Patch unavailable from GitHub.')
end

Then('the summary should put the outcome and changes before its reading guide') do
  body = wait_for_summary.fetch(:body)
  expect(body).to start_with("### 🤖 Abgleich summary\n\nCI now runs feature groups separately")
  expect(body).to include("**What changes**\n\n- Six feature groups have matching local commands.",
                          '- Coverage profiles stay isolated until aggregation.',
                          '- Deployment waits for both packages and Docker images.')
  expect(body.index('**What changes**')).to be < body.index('**Where to look**'), 'expected the changes before reading pointers'
end

Then('its reading guide should keep files in change order') do
  body = Abgleich.github.replies.last.fetch(:body)
  paths = ['.circleci/config.yml', 'Makefile', 'scripts/coverage\\-workspace']
  paths.each do |path|
    expect(body).to include("- [#{path}]"), "expected a bulleted reading pointer for #{path}"
  end
  paths.each_cons(2) do |earlier, later|
    expect(body.index(earlier)).to be < body.index(later), "expected #{earlier} before #{later} in reading order"
  end
end

Then('its analysis details should stay collapsed') do
  body = Abgleich.github.replies.last.fetch(:body)
  expect(body.index('**Where to look**')).to be < body.index('<details>'), 'expected routine details after the reading guide'
  expect(body.index('**🔖 Commit:**')).to be > body.index('<details>'), 'expected the commit inside the collapsed details'
  expect(body).to include("<summary>🔎 Summary details</summary>\n", '**🔖 Commit:**', 'not executed.', '</details>')
  File.write('reports/summary-preview.md', body)
end

Then('the unformatted answer should retain {string}') do |evidence|
  wait_for { Abgleich.github.replies.last&.fetch(:body)&.include?('Requests stay queued.') }.to be(true)
  body = Abgleich.github.replies.last.fetch(:body)
  expect(body).to include("Changes:\n", evidence), 'expected the original change list to remain visible'
  expect(body).not_to include('**What changes**'), 'expected an unexpected list to stay plain text'
end

Then('the summary should retain the deleted patch without linking the removed file') do
  wait_for { Abgleich.github.replies.last&.fetch(:body)&.include?('The old entry point was removed.') }.to be(true)
  body = Abgleich.github.replies.last.fetch(:body)
  repository = Abgleich::GitHubRepository::DEFAULT_REPOSITORY
  sha = Abgleich.github.pull_state('contribution').dig(:head, :sha)
  expect(body).not_to include("https://github.com/#{repository}/blob/#{sha}/main.go"), 'expected no link to a missing head file'
  input = Abgleich.openai.requests.last.fetch('input')
  expect(input).to include("File: main.go (removed)\n@@ -1,2 +0,0 @@\n-package worker\n-old\n"), 'expected the removed file patch'
end

Then('the summary should show the answer without active markup or mentions') do
  wait_for { Abgleich.github.replies.last&.fetch(:body)&.include?('alert') }.to be(true)
  body = Abgleich.github.replies.last.fetch(:body)
  expect(body).to include('&lt;script&gt;', "@\u200beveryone", '\\[click\\]\\(', '\\!\\[track\\]\\(')
  expect(body).not_to include('<script>', '@everyone', '[click](', '![track](')
  expect(body).to include('<span>$</span>HOME', '<span>$</span>\\(value args\\)')
  expect(body).to include("\n\n&#32;   echo <span>$</span>HOME", "\n\n&#9;echo <span>$</span>HOME")
  expect(body).to include("\n\n&#32;   echo <span>$</span>CRLF", "\n\n&#9;echo <span>$</span>CR")
  expect(body).not_to match(/^[ \t]/), 'expected escaped prose to avoid accidental indented code blocks'
  prose = body.gsub(/\]\(<[^>\n]*>\)/, '').gsub('<span>$</span>', '')
  expect(prose).not_to include('$'), 'expected literal dollars to stay outside GitHub math rendering'
end

Then('the summary should preserve complete dollar-bearing links') do
  body = Abgleich.github.replies.last.fetch(:body)
  links = [
    ['https://example.invalid/$metadata', 'https://example.invalid/<span>$</span>metadata'],
    ['https://example.invalid/$value$', 'https://example.invalid/<span>$</span>value<span>$</span>'],
    ['http://example.invalid/items?$filter=active&$top=5#details',
     'http://example.invalid/items?<span>$</span>filter\\=active&amp;<span>$</span>top\\=5\\#details'],
    ['http://www.example.invalid/$metadata', 'www.example.invalid/<span>$</span>metadata'],
    ['https://example.invalid/items($value)', 'https://example.invalid/items\\(<span>$</span>value\\)']
  ]
  links.each do |destination, label|
    expect(body).to include("[#{label}](<#{CGI.escapeHTML(destination)}>)"), "expected a complete link to #{destination}"
  end
  expect(body).to include('](<https://example.invalid/items($value)>)\\).'), 'expected sentence punctuation outside the destination'
end

Then('the existing summary should satisfy the waiting request') do
  expect(Abgleich.github.replies.map { |reply| reply[:body] }).to eq([@existing_summary_body])
  expect(Abgleich.openai.requests).to be_empty, 'expected the waiting request to reuse the existing summary'
end

Then('the existing App summary should remain the only summary') do
  expect_summary_check
  expect(Abgleich.github.replies.map { |reply| reply[:body] }).to eq([@existing_summary_body])
end

Then('ordinary automation should continue while those requests wait') do
  next_checks = Abgleich.job_logs('automerge').length + 2
  wait_for { Abgleich.job_logs('automerge').length }.to be >= next_checks, 'expected ordinary automation to continue while summaries wait'
  expect_successful_check('automerge')
  expect(Abgleich.openai.requests).to be_empty, 'expected the accepted requests to remain waiting'
end
