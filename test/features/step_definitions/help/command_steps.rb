# frozen_string_literal: true

Given('the help request has already been edited') do
  @comment_event = Abgleich.github.add_comment('contribution', body: '/ab help')
  Abgleich.github.change_comment(@comment_event.fetch(:comment).fetch('id'), :updated_at, '2026-01-01T00:00:06Z')
end

Then('the App should post a help guide listing every command and its safeguards') do
  replies = Abgleich.github.replies
  expect(replies.length).to eq(1), 'expected one help guide in the PR conversation'
  body = replies.first.fetch(:body)
  expect(body).to start_with("### 🤖 Abgleich commands\n")
  commands = body.scan(%r{^\| [^|]+ \| `(/ab [a-z]+(?: [a-z]+)*)` \| [^|]+ \|$}).flatten
  expect(commands).to match_array(['/ab help', '/ab status', '/ab automerge', '/ab summarise', '/ab diagnose release',
                                   '/ab review', '/ab review code', '/ab review security', '/ab review test', '/ab review doc'])
  expect(body).to include('disable any active auto-merge', 'Leave command comments unedited')
  expect_issue_sharing_warning(body)
  expect(body).to include('Release diagnosis shares selected deployment facts with the configured AI provider',
                          'the version-matched error count and messages.',
                          'The diagnosis is visible to anyone who can read the PR')
  expect_no_automation_mutations
end

Then('no help guide should be published') do
  expect(Abgleich.github.reply_requests).to eq(0), 'expected no attempt to publish a help guide'
end
