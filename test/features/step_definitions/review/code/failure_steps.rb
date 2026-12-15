# frozen_string_literal: true

Given('the AI provider stalls partway through its first review response') do
  Abgleich.use_config('review_code_http_timeout')
  Abgleich.openai.mode = 'stalled first response body'
end

Given('the provider stalls while explaining {string}') do |rejection|
  Abgleich.use_config('review_code_http_timeout')
  Abgleich.openai.mode = "stalled rejection: #{rejection}"
end

Given('two reviews need to retry while a third occupies the worker') do
  Abgleich.openai.mode = 'two queued retries'
end

When('the pull request changes while the code review is waiting to retry') do
  wait_for { Abgleich.job_logs('code') }.to include(a_hash_including('error' => a_string_including('retry scheduled')))
  pull = Abgleich.github.pull_state('contribution')
  @requested_head_sha = pull.dig(:head, :sha)
  @requested_base_sha = pull.dig(:base, :sha)
  Abgleich.github.change_summary_state('head changed')
end

Then('the first generation should report an AI HTTP timeout') do
  wait_for { Abgleich.logs }.to include(a_hash_including('msg' => 'ai generation', 'task' => 'code', 'level' => 'error',
                                                         'error' => a_string_including('The AI HTTP request timed out.')))
end

Then('the code review job should report {string} for the source failure') do |reason|
  diagnostic = {
    'missing or failed data' => 'github: source query returned missing or failed data',
    'a rate limit' => 'github: rate limit reached'
  }.fetch(reason)
  wait_for do
    Abgleich.job_logs('code').find { |record| record.fetch('error', '').start_with?('Source collection for ') }
  end.to include('msg' => 'job finished', 'level' => 'error', 'error' => a_string_ending_with(diagnostic))
  expect(Abgleich.logs.to_json).not_to include('upstream-only-source-path.go')
  expect(@failure_body).to include('Check GitHub availability, App source permissions, and source validation errors in the worker logs.')
  expect(@failure_body).not_to include(diagnostic, 'upstream-only-source-path.go')
end

Then('each failed retry should finish in its own code review job run') do
  wait_for { Abgleich.github.replies.count { |reply| reply[:body].start_with?('### ❌ Abgleich') } }.to eq(2)
  wait_for { Abgleich.job_logs('code').count { |entry| entry['error'].to_s.include?('queued command retry') } }.to eq(2)
end
