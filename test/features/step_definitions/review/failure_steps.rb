# frozen_string_literal: true

Given('the AI provider rejects the review because of {string}') do |problem|
  Abgleich.openai.mode = "diagnostic #{problem}"
end

Given('the AI provider is temporarily unavailable for security review') do
  Abgleich.openai.mode = 'temporary security outage'
end

Given('the AI provider stalls partway through its first review response') do
  Abgleich.use_config('codereview_http_timeout')
  Abgleich.openai.mode = 'stalled first response body'
end

Given('the provider stalls while explaining {string}') do |rejection|
  Abgleich.use_config('codereview_http_timeout')
  Abgleich.openai.mode = "stalled rejection: #{rejection}"
end

Given('two reviews need to retry while a third occupies the worker') do
  Abgleich.openai.mode = 'two queued retries'
end

When('the pull request changes while the code review is waiting to retry') do
  wait_for { Abgleich.job_logs('codereview') }.to include(a_hash_including('error' => a_string_including('retry scheduled')))
  pull = Abgleich.github.pull_state('contribution')
  @requested_head_sha = pull.dig(:head, :sha)
  @requested_base_sha = pull.dig(:base, :sha)
  Abgleich.github.change_summary_state('head changed')
end

Then('the first generation should report an AI HTTP timeout') do
  wait_for { Abgleich.logs }.to include(a_hash_including('msg' => 'ai generation', 'task' => 'codereview', 'level' => 'error',
                                                         'error' => a_string_including('The AI HTTP request timed out.')))
end

Then('the job error should identify the review request at {string}') do |stage|
  repository = @comment_event.fetch(:repository).fetch(:full_name)
  pull = @comment_event.fetch(:issue).fetch(:number)
  comment = @comment_event.fetch(:comment)
  command = comment.fetch('body').delete_prefix('/ab ')
  request = %(#{stage} for "#{repository}" pull request ##{pull} (comment #{comment.fetch('id')}):)
  wait_for { Abgleich.job_logs(command) }.to include(a_hash_including('level' => 'error', 'error' => a_string_including(request)))
end

Then('its failure comment should explain {string} with recovery advice') do |reason|
  @failure_body = Abgleich.github.replies.last.fetch(:body)
  visible, = @failure_body.split('<details>', 2)
  expect(visible).to include('### ❌ Abgleich', reason, '**🛠️ Recovery:**', 'Post a new `/ab ')
  expect(@failure_body).not_to include('<!-- abgleich:'), 'expected failed attempts to permit a fresh request'
  command = @comment_event.fetch(:comment).fetch('body').delete_prefix('/ab ')
  wait_for { Abgleich.job_logs(command) }.to include(a_hash_including('level' => 'error', 'error' => a_kind_of(String)))
end

Then('its failure comment should be posted once') do
  failures = Abgleich.github.replies.select { |reply| reply.fetch(:body).start_with?('### ❌ Abgleich') }
  expect(failures.length).to eq(1), 'expected one final failure comment for the original request'
end

Then('the code review job should report {string} for the source failure') do |reason|
  diagnostic = {
    'missing or failed data' => 'github: source query returned missing or failed data',
    'a rate limit' => 'github: rate limit reached'
  }.fetch(reason)
  wait_for do
    Abgleich.job_logs('codereview').find { |record| record.fetch('error', '').start_with?('Source collection for ') }
  end.to include('msg' => 'job finished', 'level' => 'error', 'error' => a_string_ending_with(diagnostic))
  expect(Abgleich.logs.to_json).not_to include('upstream-only-source-path.go')
  expect(@failure_body).to include('Check GitHub availability, App source permissions, and source validation errors in the worker logs.')
  expect(@failure_body).not_to include(diagnostic, 'upstream-only-source-path.go')
end

Then('its failure details should show a provider retry delay of {string}') do |delay|
  expect(@failure_body.lines(chomp: true)).to include("  - **⏳ Provider retry delay:** #{delay}")
end

Then('the failure should identify provider turn {int}') do |turn|
  expect(@failure_body.lines(chomp: true)).to include("  - **🔢 Provider turn:** #{turn}")
  expect(Abgleich.logs).to include(a_hash_including('msg' => 'ai generation', 'level' => 'error', 'provider_turn' => turn))
end

Then('no review failure comment should be posted') do
  expect(Abgleich.github.replies).not_to include(a_hash_including(body: a_string_starting_with('### ❌ Abgleich')))
end

Then('its folded failure details should identify the request and revisions') do
  visible, details = @failure_body.split('<details>', 2)
  pull = Abgleich.github.pull_state('contribution')
  request = "#issuecomment-#{@comment_event.fetch(:comment).fetch('id')}"
  model = @comment_event.fetch(:comment).fetch('body').include?('secreview') ? 'test-security' : 'test-review'
  expect(details).to include('<summary>🔎 Failure details</summary>', '**📍 Stage:** AI generation', request,
                             pull.dig(:head, :sha), pull.dig(:base, :sha), model.gsub('-', '\\-'),
                             '**📊 Tokens:** Unavailable', '</details>')
  expect(visible).not_to include(pull.dig(:head, :sha), pull.dig(:base, :sha), '**🌐 HTTP status:**')
end

Then('the provider failure diagnostics should be:') do |table|
  expected = table.rows_hash
  expected['http_status'] = expected.fetch('http_status').to_i
  expected['provider_request_id'] = 'req_0123456789abcdef0123456789abcdef'
  expected['provider_request_id'] = '' if Abgleich.openai.mode == 'diagnostic unrecognized diagnostics'
  wait_for { Abgleich.logs }.to include(a_hash_including('msg' => 'ai generation', 'level' => 'error', 'provider_turn' => 1, **expected))
  diagnostics = ['- **🔌 Provider:** openai', '  - **🔢 Provider turn:** 1', "  - **🌐 HTTP status:** #{expected.fetch('http_status')}"]
  expect(@failure_body).to include(diagnostics.join("\n"))
  expected.except('http_status').each_value do |value|
    expect(@failure_body).to include(value.gsub('_', '\\_')) unless value.empty?
  end
  if Abgleich.openai.mode == 'diagnostic unrecognized diagnostics'
    expect(@failure_body.scan('Unavailable or unrecognized.').length).to eq(3), 'expected unknown provider fields to be withheld'
  end
end

Then('provider error contents should remain private') do
  exposed = Abgleich.logs.to_json + @failure_body
  expect(exposed).not_to include('nonnative-summary-key', 'func Worker() bool', 'provider-private-detail', '@everyone',
                                 'https://untrusted.invalid', '<script>', 'sk-provider-secret')
end

Then('each failed retry should finish in its own code review job run') do
  wait_for { Abgleich.github.replies.count { |reply| reply[:body].start_with?('### ❌ Abgleich') } }.to eq(2)
  wait_for { Abgleich.job_logs('codereview').count { |entry| entry['error'].to_s.include?('queued command retry') } }.to eq(2)
end
