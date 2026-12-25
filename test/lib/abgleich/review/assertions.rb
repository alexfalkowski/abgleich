# frozen_string_literal: true

module Abgleich
  # Check published reviews, finding identities, and follow-up replies.
  module Assertions
    def expect_inert_review_text(body)
      expect(body).to include('&lt;script&gt;', "@\u200beveryone", '\\[click\\]')
      expect(body).not_to include('<script>', '@everyone', '[click](')
      expect(body.delete('\\')).to include('api_key=example', 'token=example')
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

    def review_finding_id(body)
      body[/Finding `(F-[a-f0-9]+)`/, 1]
    end

    def inline_finding_ids(review)
      ids = review.fetch(:comments).map { |comment| review_finding_id(comment.fetch(:body)) }
      expect(ids).not_to include(nil), 'expected an identity in each inline blocker'
      ids
    end

    def expect_review_history_reply(message)
      request = "#issuecomment-#{@comment_event.fetch(:comment).fetch('id')}"
      wait_for { Abgleich.github.replies.map { |reply| reply.fetch(:body) } }.to include(a_string_including(message, request))
    end
  end
end
