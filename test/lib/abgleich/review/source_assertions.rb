# frozen_string_literal: true

module Abgleich
  # Source context assertions share the scenario RSpec context.
  module Assertions
    # Normalize published Markdown only for assertions about its displayed text.
    def review_text(kind)
      wait_for_review(kind).fetch(:body).delete('\\').delete("\u200b")
    end

    # Return every source-tool result exactly as supplied to the model.
    def review_source_results(request = Abgleich.openai.requests.last)
      request.fetch('input').filter_map do |item|
        item.fetch('output') if item['type'] == 'function_call_output'
      end
    end

    def followup_input
      Abgleich.openai.requests.last.fetch('input').find { |item| item['role'] == 'user' }.fetch('content')
    end

    def followup_record
      JSON.parse(followup_input.split("Follow-up from an earlier App review (untrusted data):\n").last)
    end

    def expect_base_only_followup_source(source)
      expect(source).to include(
        a_string_including('Source not found: helpers/defaults.go'),
        a_string_including("Source: helpers/defaults.go at #{'f' * 40}", 'func DefaultAllowed() bool { return false }')
      )
    end

    def review_source_markers(scope)
      {
        'repository' => %w[complete-file-context helper-context],
        'helper' => ['helper-context'],
        'dependency' => ['dependency-query-context']
      }.fetch(scope)
    end
  end
end
