# frozen_string_literal: true

When('GitHub suspends the installation while two accepted {string} requests are pending') do |command|
  @failed_job = command.delete_prefix('review ')
  Abgleich.github.add_pull('waiting-contribution', auto_merge: false, current: true)
  Abgleich.openai.pause_responses
  Nonnative.start

  @failed_requests = %w[contribution waiting-contribution].map do |branch|
    event = Abgleich.github.add_comment(branch, body: "/ab #{command}")
    expect(Abgleich.deliver_comment(event).code).to eq(204), "expected the request for #{branch} to complete delivery"
    id = event.fetch(:comment).fetch('id')
    expect(Abgleich.github.comment_reactions(id)).to contain_exactly('eyes', '+1'), "expected the request for #{branch} to be accepted"
    if branch == 'contribution'
      wait_for { Abgleich.openai.requests.length }.to eq(1), 'expected the first request to reach inference before suspension'
    end
    event
  end
  Abgleich.github.fail_with('suspended installation')
ensure
  Abgleich.openai.resume_responses
end

Then('the job error should identify both requests and their failed stages') do
  cause = 'github: installation does not match the configured app and owner or is suspended'
  job = nil
  wait_for do
    job = Abgleich.job_logs(@failed_job).find do |record|
      record['msg'] == 'job finished' && record['level'] == 'error' && record.fetch('error').include?(cause)
    end
  end.not_to be_nil, "expected #{@failed_job} to log the installation failure"

  error = job.fetch('error')
  @failed_requests.zip(['publication', 'request recheck']).each do |event, stage|
    repo = event.fetch(:repository).fetch(:full_name)
    pull = event.fetch(:issue).fetch(:number)
    comment = event.fetch(:comment)
    expect(error).to include(%(#{stage} for "#{repo}" pull request ##{pull} (comment #{comment.fetch('id')}): #{cause}))
    expect(error).not_to include(comment.fetch('body'))
  end
end

Then('neither request should publish a reply or review') do
  expect(Abgleich.github.reply_requests).to eq(0), 'expected neither request to attempt a reply'
  expect(Abgleich.github.native_reviews).to be_empty, 'expected neither request to publish a review'
  expect(Abgleich.openai.requests.length).to eq(1), 'expected the request that failed its recheck to skip inference'
end
