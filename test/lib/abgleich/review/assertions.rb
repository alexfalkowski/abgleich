# frozen_string_literal: true

module Abgleich
  # Check published reviews, finding identities, and follow-up replies.
  module Assertions
    def configured_review_kinds
      kinds = Abgleich.config.review.filter_map { |kind, settings| kind.to_s if settings.key?(:model) }
      expect(kinds).not_to be_empty, 'expected at least one configured review'
      kinds
    end

    def review_request_link
      "#issuecomment-#{@comment_event.fetch(:comment).fetch('id')}"
    end

    def expect_issue_sharing_warning(body)
      expect(body).to include('PR description ends with `Closes #N` or `Refs #N` before optional AI attribution',
                              'shares the issue title and body from this repository')
    end

    def expect_inert_review_text(body)
      expect(body).to include('&lt;script&gt;', "@\u200beveryone", '\\[click\\]')
      expect(body).not_to include('<script>', '@everyone', '[click](')
      expect(body.delete('\\')).to include('api_key=example', 'token=example')
    end

    def expect_review_identity(kind, missing_usage: false)
      body = wait_for_review(kind).fetch(:body)
      pull = Abgleich.github.pull_state('contribution')
      expect(body).to include(pull.dig(:head, :sha), pull.dig(:base, :sha), review_request_link), "expected #{kind} request and revisions"
      expect_review_findings(body, kind)
      tokens = missing_usage ? 'Unavailable.' : '100 input (0 cached, 0 cache writes), 40 output'
      expect_review_usage(body, kind, tokens)
      expect_review_scope(body)
      expect_no_automation_mutations
    end

    def expect_review_findings(body, kind)
      findings = {
        'code' => ['Worker now always returns false', 'preserve its successful result'],
        'security' => ['Untrusted query input reaches SQL execution', 'Use parameterized queries'],
        'doc' => ['The README promises success', 'Correct the example result'],
        'test' => ['The test calls Worker without asserting its result', 'Restore the behavioral assertion']
      }.fetch(kind)
      expect(body).to include(*findings), "expected the #{kind} review findings"
    end

    def expect_review_usage(body, kind, tokens)
      model = { 'code' => 'test\\-review', 'security' => 'test\\-security', 'test' => 'test\\-quality', 'doc' => 'test\\-doc' }.fetch(kind)
      expect(body).to include(model, "**Tokens:** #{tokens}"), 'expected provider model and usage for the whole review'
      expect(body).not_to include('$', 'Estimated token cost')
    end

    def expect_review_scope(body)
      expect(body).to match(/patch/i), 'expected the review to identify its changed-file context'
      expect(body).to include('read-only lookups', 'Code and tests were not executed', 'does not certify security')
      expect(body).not_to include('Citations were checked'), 'expected no claim of source citation validation'
    end

    def expect_no_review_source(kind)
      expect_review_check(kind)
      expect(Abgleich.openai.requests).to be_empty, "expected no inference after the #{kind} review check"
    end

    def expect_no_completed_review(kind)
      expect_review_check(kind)
      expect(reviews_for(kind)).to be_empty, "expected no completed #{kind} review"
    end

    def expect_review_cancellation(kind, reason)
      body = wait_for_review_cancellation(kind)
      expect_review_check(kind)
      expect(body).to include(reason, review_request_link)
      expect(body).not_to include('<!-- abgleich:')
      expect(Abgleich.github.review_cancellations(kind).length).to eq(1), "expected one #{kind} cancellation comment for the request"
      expect_no_automation_mutations
    end

    def review_finding_id(body)
      body[/Finding `(F-[a-f0-9]+)`/, 1]
    end

    def inline_finding_ids(review)
      ids = review.fetch(:comments).map { |comment| review_finding_id(comment.fetch(:body)) }
      expect(ids).not_to include(nil), 'expected an identity in each inline blocker'
      ids
    end

    def expect_review_history_reply(message)
      wait_for { Abgleich.github.replies.map { |reply| reply.fetch(:body) } }.to include(a_string_including(message, review_request_link))
    end
  end
end
