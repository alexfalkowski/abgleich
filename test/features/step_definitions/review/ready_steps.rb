# frozen_string_literal: true

Given('a contribution from {string} by a maintainer') do |source|
  Abgleich.github.add_pull('contribution', author: 'maintainer', author_id: 77, fork: source == 'a fork', auto_merge: false, current: true)
end

When('GitHub reports {string} from {string} with {string} access') do |action, actor, permission|
  pull = Abgleich.github.pull_state('contribution')
  sender = actor == 'the author' ? pull.fetch(:user) : { login: 'another-maintainer', id: 88 }
  @ready_response = deliver_pull_request_event(action, pull, sender, permission)
end

Given('the App has posted a review reminder on a pull request') do
  Abgleich.use_config('codereview')
  pull = Abgleich.github.add_pull('contribution', author: 'maintainer', author_id: 77, auto_merge: false, current: true)
  response = deliver_pull_request_event('ready_for_review', pull, pull.fetch(:user), 'write')
  expect(response.code).to eq(204), 'expected the ready notification to succeed'
  reminder = Abgleich.github.replies.fetch(0)
  expect(reminder.fetch(:body)).to eq('/ab review')
  issue = { number: pull.fetch(:number), pull_request: {} }
  @comment_event = Abgleich.github.repository_notification(action: 'created').merge(issue:, comment: reminder)
end

When('GitHub delivers the reminder with {int} human review requests in progress') do |count|
  pending = Array.new(count) do |index|
    branch = "contribution-#{index}"
    Abgleich.github.add_pull(branch, auto_merge: false, current: true)
    event = Abgleich.github.add_comment(branch, body: '/ab review')
    [event, [:discussion, event.fetch(:issue).fetch(:number)]]
  end
  while_webhooks_wait_for_github(*pending) { @comment_response = Abgleich.deliver_comment(@comment_event) }
end

Then('the App should acknowledge the reminder without reacting to it') do
  expect(@comment_response.code).to eq(204), 'expected the reminder to be acknowledged'
  expect(Abgleich.github.comment_reactions(@comment_event.dig(:comment, :id))).to be_empty
end

Then('the ready notification should return HTTP {int}') do |status|
  expect(@ready_response.code).to eq(status), 'unexpected ready-for-review webhook status'
end

Then('the App should have posted {int} review command comments') do |count|
  bodies = Abgleich.github.replies.map { |reply| reply.fetch(:body) }
  expect(bodies).to eq(['/ab review'] * count), "expected #{count} /ab review comments"
end

def deliver_pull_request_event(action, pull, sender, permission)
  Abgleich.github.set_collaborator(sender.fetch(:login), id: sender.fetch(:id), permission:)
  event = Abgleich.github.repository_notification(action:).merge(pull_request: pull, sender: sender.merge(type: 'User'))
  Nonnative.start
  Abgleich.deliver_event('pull_request', event)
end
