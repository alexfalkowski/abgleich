# frozen_string_literal: true

module Abgleich
  # Set up earlier blockers and request verification across revisions.
  module ReviewContext
    def record_original_blockers
      Abgleich.openai.mode = 'review inline findings'
      complete_review_request('code')
      @original_review = Abgleich.github.native_reviews.last
      @original_finding_ids = inline_finding_ids(@original_review)
      expect(@original_finding_ids.length).to eq(2), 'expected the code review to publish two blockers'
    end

    def rebase_reviewed_contribution
      Abgleich.github.change_summary_state('base changed', revision: 'e' * 40)
      Abgleich.github.change_summary_state('head changed')
      Abgleich.github.file_mode = 'test review'
    end

    def request_followup_on_moved_base
      Abgleich.github.change_summary_state('base changed', revision: 'f' * 40)
      Abgleich.github.fail_with('source new file on the base')
      Abgleich.openai.mode = 'review source a new base file'
      @base_followup_review = wait_for_requested_review('code', queue_review('code'))
      @base_followup_evidence = followup_record
      @base_followup_source = review_source_results
    end

    def review_followup_fix(head, mode)
      @fixed_head = head
      Abgleich.github.change_summary_state('head changed', revision: head)
      Abgleich.github.file_mode = 'fixed follow-up'
      Abgleich.openai.mode = mode
      @comment_event = queue_review('code')
      @fix_review = wait_for_requested_review('code', @comment_event)
    end
  end
end
