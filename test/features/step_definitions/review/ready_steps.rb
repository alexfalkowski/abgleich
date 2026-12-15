# frozen_string_literal: true

Given('a contribution from {string} by a maintainer') do |source|
  Abgleich.github.add_pull('contribution', author: 'maintainer', author_id: 77, fork: source == 'a fork', auto_merge: false, current: true)
end

Given('the App has posted a bare review command on a pull request') do
  Abgleich.use_config('review_code')
  pull = Abgleich.github.add_pull('contribution', auto_merge: false, current: true)
  number = pull.fetch(:number)
  reminder = Abgleich.github.publish_reply(Abgleich::GitHubRepository::DEFAULT_REPOSITORY, number, '/ab review')
  issue = { number:, pull_request: {} }
  @comment_event = Abgleich.github.repository_notification(action: 'created').merge(issue:, comment: reminder)
  Nonnative.start
end

When('GitHub reports {string} from {string} with {string} access') do |action, actor, permission|
  pull = Abgleich.github.pull_state('contribution')
  sender = {
    'the author' => pull.fetch(:user).merge(type: 'User'),
    'another account' => { login: 'another-maintainer', id: 88, type: 'User' },
    'a CI bot' => { login: 'ci[bot]', id: 99, type: 'Bot' }
  }.fetch(actor)
  @ready_response = deliver_pull_request_event(action, pull, sender, permission)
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

Then('the App should have posted {int} review guides') do |count|
  bodies = Abgleich.github.replies.map { |reply| reply.fetch(:body) }
  expect(bodies.length).to eq(count), "expected #{count} review guides"
  bodies.each do |body|
    expect(body).to start_with('### 🤖 Request an Abgleich review')
    expect(body).to include('post a new PR comment containing only the command', '**Conversation**',
                            '| 🔍 All enabled reviews | `/ab review` |', '| 🔬 Code | `/ab review code` | Correctness and regressions',
                            '| 🛡️ Security | `/ab review security` | Security issues',
                            '| 🧪 Test quality | `/ab review test` | Whether tests cover changed behavior')
    warning = body.split("\n\n").last
    expect(warning).to start_with("> [!WARNING]\n> ")
    expect(warning).to include('Editing it cancels queued or running reviews', 'post a new comment with the same command')
  end
end

def deliver_pull_request_event(action, pull, sender, permission)
  Abgleich.github.set_collaborator(sender.fetch(:login), id: sender.fetch(:id), permission:)
  event = Abgleich.github.repository_notification(action:).merge(pull_request: pull, sender:)
  Nonnative.start
  Abgleich.deliver_event('pull_request', event)
end
