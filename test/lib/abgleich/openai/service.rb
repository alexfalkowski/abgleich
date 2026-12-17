# frozen_string_literal: true

module Abgleich
  class OpenAIService < Nonnative::HTTPService
    SUMMARY = <<~TEXT
      The worker now processes requests predictably.

      Changes:
      Requests wait in a background queue.
      Other comment commands stay responsive.

      Where to look:
      test.go: check how requests are processed.
    TEXT

    SUMMARY_WITH_HOSTILE_PROSE = "The worker now processes requests predictably.\n\nChanges:\n" \
                                 '<script>alert(1)</script> @everyone [click](https://untrusted.invalid) ' \
                                 '![track](https://untrusted.invalid/image) Keep $HOME and $(value args) literal.' \
                                 "\n\n    echo $HOME\n\n\techo $HOME\n\r\n\r\n    echo $CRLF\r\r\techo $CR" \
                                 "\n\nLiteral prose resumes with $HOME. " \
                                 'https://example.invalid/$metadata https://example.invalid/$value$ ' \
                                 'http://example.invalid/items?$filter=active&$top=5#details ' \
                                 'www.example.invalid/$metadata (https://example.invalid/items($value)).'

    SUMMARY_OF_CI_WORKFLOW = <<~TEXT
      CI now runs feature groups separately and combines their coverage before release.

      Changes:
      Six feature groups have matching local commands.
      Coverage profiles stay isolated until aggregation.
      Deployment waits for both packages and Docker images.

      Where to look:
      .circleci/config.yml: follow the test groups through coverage and deployment.
      Makefile: find the local command for each group.
      scripts/coverage-workspace: see how coverage is kept separate between groups.
    TEXT

    SUMMARY_WITH_EXTRA_CHANGES = <<~TEXT
      Requests stay queued.

      Changes:
      Requests wait in a queue.
      Commands remain responsive.
      Requests keep their revision.
      Restart drops pending requests.
    TEXT

    SUMMARY_WITH_LIMITS = <<~TEXT
      The worker now processes requests predictably.

      Where to look:
      main.go: handles the incoming requests.
      worker.go: processes requests in the background.
      test.go: tests cover the reported behavior.

      Limits: image.png has no patch. @everyone [details](https://untrusted.invalid)
    TEXT

    RELEASE_UPDATE_STEP = 'Open the Pulumi update for the latest rollout details.'

    RELEASE_DIAGNOSES = {
      'configuration error' => ['The released service rejected the configuration key queries.concurrency.',
                                'Compare the deployed configuration with the fields supported by the released version.'],
      'missing release next step' => ['The released service rejected the configuration key queries.concurrency.', '']
    }.freeze

    CACHE_USAGE = {
      'cached usage' => { cached_tokens: 20, cache_write_tokens: 0 },
      'cache writes' => { cached_tokens: 20, cache_write_tokens: 30 },
      'invalid usage' => { cached_tokens: 101, cache_write_tokens: 0 },
      'overlapping writes' => { cached_tokens: 80, cache_write_tokens: 30 }
    }.freeze

    REVIEW_FAILURES = {
      'rate limiting' => [429, 'rate_limit_exceeded', 'rate_limit_error', { 'Retry-After' => '2' }],
      'a rate limit longer than one minute' => [429, 'rate_limit_exceeded', 'rate_limit_error', { 'Retry-After' => '61' }],
      'a fractional rate limit' => [429, 'rate_limit_exceeded', 'rate_limit_error', { 'Retry-After' => '60.5' }],
      'a rate limit specified in milliseconds' => [429, 'rate_limit_exceeded', 'rate_limit_error',
                                                   { 'Retry-After-Ms' => '61000', 'Retry-After' => '2' }],
      'an explicit retry veto' => [503, 'server_error', 'server_error', { 'X-Should-Retry' => 'false', 'Retry-After' => '2' }],
      'exhausted quota with a retry delay' => [429, 'insufficient_quota', 'insufficient_quota', { 'Retry-After' => '3' }],
      'a failed response with a retry delay' => [200, 'server_error', 'server_error', { 'Retry-After' => '61' }],
      'an unavailable provider' => [503, 'server_error', 'server_error'],
      'invalid credentials' => [401, 'invalid_api_key', 'authentication_error'],
      'insufficient quota' => [429, 'insufficient_quota', 'insufficient_quota'],
      'too much source' => [400, 'context_length_exceeded', 'invalid_request_error'],
      'invalid reasoning state' => [400, 'invalid_encrypted_content', 'invalid_request_error'],
      'denied access' => [403, nil, 'permission_error'],
      'an unavailable model' => [404, 'model_not_found', 'invalid_request_error'],
      'unrecognized diagnostics' => [400, 'nonnative-summary-key', 'func Worker() bool']
    }.freeze

    before do
      content_type :json
      halt 401 unless request.env['HTTP_AUTHORIZATION'] == 'Bearer nonnative-summary-key'
    end

    post '/v1/responses' do
      payload = JSON.parse(request.body.read)
      mode = prepare_response(payload)
      stalled_rejection(mode) if mode&.start_with?('stalled rejection:')
      halt 200, stalled_response_body if mode == 'stalled first response body' && Abgleich.openai.requests.one?
      sleep 0.8 if mode == 'slow'
      # The 3s test job allows at most 1.5s for inference.
      sleep 2 if mode == 'timeout'
      halt 429, { error: { message: 'Rate limited', type: 'rate_limit_error' } }.to_json if mode == 'rate limit'
      halt 400, { error: { message: 'Context window exceeded', code: 'context_length_exceeded' } }.to_json if mode == 'context limit'
      halt 200, 'null' if mode == 'null response'

      halt 200, source_review_response(payload, mode).to_json if mode&.start_with?('review source')

      output = payload.fetch('model') == 'test-review' ? review_output(payload, mode) : SUMMARY
      output = review_output(payload, mode) if %w[test-security test-quality].include?(payload.fetch('model'))
      output = release_diagnosis(mode) if payload.fetch('model') == 'test-diagnosis'
      case mode
      when 'hostile prose' then output = SUMMARY_WITH_HOSTILE_PROSE
      when 'ci workflow' then output = SUMMARY_OF_CI_WORKFLOW
      when 'extra changes' then output = SUMMARY_WITH_EXTRA_CHANGES
      when 'empty changes' then output = "Requests stay queued.\n\nChanges:\n"
      when 'limits note' then output = SUMMARY_WITH_LIMITS
      when 'removed pointer' then output = "The old entry point was removed.\n\nWhere to look:\nmain.go: deleted entry point."
      end
      { id: 'resp_summary', object: 'response', status: mode == 'incomplete' ? 'incomplete' : 'completed',
        model: mode == 'different response model' ? 'other-model' : payload.fetch('model'),
        output: response_output(response_content(output, mode), mode),
        usage: token_usage(mode) }.to_json
    end

    private

    def release_diagnosis(mode)
      return '{' if mode == 'malformed release assessment'

      fallback = ['The linked Pulumi check records the stack update outcome.', RELEASE_UPDATE_STEP]
      summary, next_step = RELEASE_DIAGNOSES.fetch(mode, fallback)
      { summary:, next_step: }.to_json
    end

    def stalled_rejection(mode)
      status, delay = mode.end_with?('a long rate limit') ? [429, '61'] : [401, '2']
      headers 'Retry-After' => delay
      halt status, stalled_response_body
    end

    def stalled_response_body
      stream do |body|
        body << '{"status":'
        sleep 2
        body << '"completed"}'
      end
    end

    def prepare_response(payload)
      Abgleich.openai.record_request(payload, endpoint: request.script_name)
      mode = Abgleich.openai.mode
      process_queued_retries if mode == 'two queued retries'
      reject_review_request('an unavailable provider') if mode == 'temporary security outage' && first_security_request?(payload)
      reject_review_request(mode.delete_prefix('diagnostic ')) if mode&.start_with?('diagnostic ')
      mode
    end

    def process_queued_retries
      case Abgleich.openai.requests.length
      when 1, 2, 5, 6 then reject_review_request('an unavailable provider')
      when 3 then sleep 2 # Keep the worker busy until both backoffs expire.
      end
    end

    def first_security_request?(payload)
      payload.fetch('model') == 'test-security' && Abgleich.openai.requests.one? { |attempt| attempt.fetch('model') == 'test-security' }
    end

    def reject_review_request(problem)
      status, code, type, retry_headers = REVIEW_FAILURES.fetch(problem)
      request_id = problem == 'unrecognized diagnostics' ? 'req_sk-provider-secret' : 'req_0123456789abcdef0123456789abcdef'
      headers 'X-Request-Id' => request_id
      headers retry_headers if retry_headers
      halt 200, { status: 'failed', error: { code: } }.to_json if status == 200
      message = 'provider-private-detail nonnative-summary-key func Worker() bool @everyone <script> https://untrusted.invalid'
      halt status, { error: { code:, type:, message:, param: 'sk-provider-secret' } }.to_json
    end

    def response_output(content, mode)
      messages = [{ id: 'msg_summary', type: 'message', role: 'assistant', status: 'completed', content: }]

      if mode == 'review a request outside the approved capabilities'
        messages << { id: 'call_review', type: 'function_call', call_id: 'call_review', name: 'mutate', arguments: '{}' }
      end

      messages
    end

    def response_content(output, mode)
      content = [{ type: 'output_text', text: output, annotations: [] }]
      refusal = { type: 'refusal', refusal: 'I cannot provide this answer.' }
      return [refusal] if mode == 'refusal'

      content << refusal if mode == 'review a refusal alongside an answer'
      content
    end

    # Usage fixtures distinguish ordinary input, cache reads/writes, and absent metadata.
    def token_usage(mode)
      return nil if mode == 'missing usage'

      usage = { input_tokens: 100, input_tokens_details: CACHE_USAGE.fetch(mode, { cached_tokens: 0, cache_write_tokens: 0 }),
                output_tokens: mode == 'negative usage' ? -1 : 40, output_tokens_details: { reasoning_tokens: 10 }, total_tokens: 140 }
      usage.delete(:input_tokens_details) if mode == 'missing cache breakdown'
      usage
    end
  end
end
