# frozen_string_literal: true

module Abgleich
  # Shared assertions evaluated in the Cucumber scenario's RSpec context.
  module Assertions
    # A later repository notification completes after earlier queued work,
    # exposing accidental checks without relying on an arbitrary sleep.
    def expect_event_barrier
      repository = 'alexfalkowski/event-control'
      Abgleich.github.add_repository(repository)
      event = Abgleich.github.repository_notification(repository:)
      expect(Abgleich.deliver_event('push', event).code).to eq(204), 'expected the control notification to be queued'
      wait_for { Abgleich.logs }.to include(a_hash_including('msg' => 'automerge event finished', 'repository' => repository))
    end

    # Observe a later completed summary check before asserting that no work occurred.
    def expect_summary_check
      next_check = Abgleich.job_logs('summarise').length + 1
      wait_for { Abgleich.job_logs('summarise').length }.to be >= next_check, 'expected a completed summary check after the request'
    end

    def expect_status_reply(body, markdown, event, **values)
      revision = Abgleich.github.pull_state('contribution').dig(:head, :sha)
      request_id = event.fetch(:comment).fetch('id')
      expected = format("#{markdown}\n", revision:, request_id:, checked_at: status_checked_at(body), **values)
      expect(body).to eq(expected)
      expect(body.length).to be < 4000, 'expected a bounded status explanation'
    end

    def status_checked_at(body)
      timestamp = body[/\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} UTC/]
      expect(timestamp).not_to be_nil
      checked_at = Time.strptime(timestamp, '%Y-%m-%d %H:%M:%S %Z')
      expect(checked_at).to be_between(Time.now.utc - 10, Time.now.utc), 'expected the actual UTC assessment time for this request'
      timestamp
    end

    def review_heading(kind)
      kind = 'documentation' if kind == 'doc'
      "### 🤖 Abgleich #{kind} review\n"
    end

    def reviews_for(kind)
      Abgleich.github.review_results.select { |review| review.fetch(:body).start_with?(review_heading(kind)) }
    end

    # Wait for publication before inspecting a successful result's contents.
    def wait_for_review(kind)
      wait_for { reviews_for(kind) }.not_to be_empty, "expected a #{kind} review"
      reviews_for(kind).last
    end

    def summaries
      Abgleich.github.replies.select { |reply| reply.fetch(:body).start_with?("### 🤖 Abgleich summary\n") }
    end

    def wait_for_summary
      wait_for { summaries }.not_to be_empty, 'expected an App summary'
      summaries.last
    end

    # Reading links keep the instruction below its file at the reviewed head.
    def summary_file_location(path)
      repository = Abgleich::GitHubRepository::DEFAULT_REPOSITORY
      sha = Abgleich.github.pull_state('contribution').dig(:head, :sha)
      "- [#{path}](https://github.com/#{repository}/blob/#{sha}/#{path})\\\n  "
    end

    # Translate human source descriptions to the fixture evidence checked by the harness.
    def source_evidence(description)
      {
        'the final changed file' => 'File: file21.go', 'the missing patch notice' => 'Patch unavailable from GitHub.',
        'the end of the combined changes' => 'test.go-patch-end',
        'the end of the large change' => 'main.go-patch-end',
        'the change to main.go' => 'File: main.go', 'the change to test.go' => 'File: test.go',
        'the updated Worker implementation' => 'func Worker() bool { return false }',
        'the updated Lookup implementation' => 'func Lookup(query string)', 'the shared tooling patch' => "+Subproject commit #{'b' * 40}"
      }.fetch(description)
    end

    # Observe this review's scheduled work before asserting absent results or source.
    def expect_review_check(kind)
      next_check = Abgleich.job_logs(kind).length + 1
      wait_for { Abgleich.job_logs(kind).length }.to be >= next_check, "expected a completed #{kind} review check"
    end

    def wait_for_review_cancellation(kind)
      wait_for { Abgleich.github.review_cancellations(kind) }.not_to be_empty, "expected a #{kind} review cancellation"
      Abgleich.github.review_cancellations(kind).last.fetch(:body)
    end

    # Advisory requests must leave merge automation, labels, and branches untouched.
    def expect_no_automation_mutations
      activity = { mutation_requests: Abgleich::GitHubService.request_counts.fetch(:mutation_requests),
                   label_requests: Abgleich.github.label_requests, accepted_actions: Abgleich.github.progress.fetch(:actions) }
      expect(activity).to eq(mutation_requests: 0, label_requests: 0, accepted_actions: 0), 'expected automation to remain untouched'
      expect_no_accepted_rebases
      expect_no_accepted_merge_actions
    end

    # Successful checks can warn about overruns, but must not carry an error.
    def expect_successful_check(job)
      wait_for do
        check = Abgleich.job_logs(job).last
        check && %w[info warn].include?(check['level']) && !check.key?('error')
      end.to be(true), "expected the latest #{job} check to finish successfully without an error"
    end

    # Wait for the latest completed check, so an earlier failure cannot satisfy recovery setup.
    def expect_failed_check(job)
      wait_for { Abgleich.job_logs(job).last }.to include('level' => 'error', 'error' => a_string_matching(/.+/))
    end

    # Skipped, rejected, and unconfirmed updates must not be reported as accepted.
    def expect_no_accepted_rebases
      expect(Abgleich.rebase_logs).to be_empty, 'expected no accepted rebase requests in the worker logs'
    end

    # Failed or unconfirmed merge operations must not be logged as accepted.
    def expect_no_accepted_merge_actions
      expect(Abgleich.logs).not_to include(a_hash_including('msg' => 'enabled pull request auto-merge'))
      expect(Abgleich.logs).not_to include(a_hash_including('msg' => 'merged pull request'))
    end

    # Identify the affected probe when a GitHub failure disrupts process health.
    def expect_healthy_worker
      %i[health readiness liveness].each do |probe|
        status = Nonnative.observability.public_send(probe).code
        expect(status).to eq(200), "#{probe} probe returned HTTP #{status}"
      end
    end
  end
end
