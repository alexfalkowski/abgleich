# frozen_string_literal: true

Given('scheduled pull request listing is unavailable') do
  Abgleich.github.fail_repository(Abgleich::GitHubRepository::DEFAULT_REPOSITORY, 'list')
end

Given('its status request is {string}') do |condition|
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab status')
  case condition
  when 'edited' then @comment_event[:action] = 'edited'
  when 'now different text' then Abgleich.github.change_comment(@comment_event[:comment]['id'], :body, '/ab automerge')
  when 'now edited' then Abgleich.github.change_comment(@comment_event[:comment]['id'], :updated_at, '2026-01-01T00:00:06Z')
  when 'a bot request'
    Abgleich.github.change_comment(@comment_event[:comment]['id'], :user, { id: 77, login: 'maintainer', type: 'Bot' })
  when 'from another author'
    Abgleich.github.change_comment(@comment_event[:comment]['id'], :user, { id: 88, login: 'someone', type: 'User' })
  when 'for another PR'
    url = 'http://localhost:11001/github/repos/alexfalkowski/infraops/issues/999'
    Abgleich.github.change_comment(@comment_event[:comment]['id'], :issue_url, url)
  end
end

Given('its {string} changes during status assessment') do |field|
  path = { 'head commit' => 'head.sha', 'base commit' => 'base.sha', 'labels' => 'labels', 'identity' => 'node_id',
           'draft' => 'draft', 'state' => 'state', 'readiness' => 'mergeable_state', 'auto-merge' => 'auto_merge' }.fetch(field)
  Abgleich.github.fail_with("before mutation:#{path}")
end

Given('its repository {string} setting changes during status assessment') do |setting|
  field = { 'auto-merge' => 'auto_merge', 'squash merging' => 'squash_merge' }.fetch(setting)
  Abgleich.github.fail_with("status settings:#{field}")
end

Given('its status authorization changes during assessment through {string}') do |change|
  Abgleich.github.fail_with("status authorization:#{change}")
end

When('a maintainer requests status while publication is slow') do
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab status')
  Nonnative.start
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  @comment_response = Abgleich.deliver_comment(@comment_event)
  @command_duration = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
end

When('GitHub delivers the same status request twice') do
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab status')
  Nonnative.start
  expect(Abgleich.deliver_comment(@comment_event).code).to eq(204), 'expected the first status request to complete'
  @comment_response = Abgleich.deliver_comment(@comment_event)
end

Then('the status reply is:') do |markdown|
  replies = Abgleich.github.replies
  expect(replies.length).to eq(1), 'expected one published status reply'
  expect_status_reply(replies.first.fetch(:body), markdown, @comment_event)
end

Then('both status replies are:') do |markdown|
  replies = Abgleich.github.replies
  expect(replies.length).to eq(2), 'expected a reply to each delivery'
  replies.each { |reply| expect_status_reply(reply.fetch(:body), markdown, @comment_event) }
end

Then('the status request should cause no automation mutations') do
  expect_no_automation_mutations
end

Then('no status reply should be published') do
  expect(Abgleich.github.replies).to be_empty, 'expected no status reply for an untrusted or inapplicable request'
  expect(Abgleich.github.reply_requests).to eq(0), 'expected no attempt to publish a status reply'
end

Then('exactly {int} status publication attempt(s) should reach GitHub') do |count|
  expect(Abgleich.github.reply_requests).to eq(count), "expected #{count} status publication attempts without automatic retries"
end

Then('status publication should not be reported as accepted') do
  comment_id = @comment_event.fetch(:comment).fetch('id')
  expect(Abgleich.github.comment_reactions(comment_id)).not_to include('+1'), 'expected no acceptance for unconfirmed publication'
  expect(Abgleich.logs).not_to include(a_hash_including('msg' => 'published pull request comment'))
end
