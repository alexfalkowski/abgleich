# frozen_string_literal: true

module Abgleich
  TOKEN_RENEWAL_FAILURES = {
    'installation token renewal rate limit' => [429, { message: 'Rate limit exceeded' }, { 'Retry-After' => '5' }],
    'installation token renewal secondary limit' => [403, { message: 'You have exceeded a secondary rate limit' },
                                                     { 'Retry-After' => '5' }],
    'installation token renewal primary limit' => [403, { message: 'API quota exhausted' },
                                                   { 'Retry-After' => '5', 'X-RateLimit-Remaining' => '0' }],
    'installation token renewal secondary without timing' => [403, { message: 'You have exceeded a secondary rate limit' }, {}],
    'installation token renewal primary without timing' => [403, { message: 'API quota exhausted' }, { 'X-RateLimit-Remaining' => '0' }],
    'installation token renewal permission' => [403, { message: 'Resource not accessible by integration' }, {}],
    'installation token renewal invalid retry' => [403, { message: 'Permission denied' }, { 'Retry-After' => 'later' }],
    'installation token renewal validation' => [422, {}, {}],
    'installation token renewal HTTP' => [503, {}, {}]
  }.freeze

  # App and comment endpoints extend the same local fake GitHub service.
  class GitHubService
    get '/app/installations/:installation' do
      halt 404 unless params.fetch('installation').to_i == INSTALLATION_ID
      GitHubService.record_installation_check
      installation = { id: INSTALLATION_ID, app_id: APP_ID, account: { login: Abgleich.github.authenticated_owner } }
      case Abgleich.github.failure
      when 'empty installation' then halt 200, ''
      when 'missing installation details' then halt 200, 'null'
      when 'mismatched installation' then installation[:id] += 1
      when 'mismatched app' then installation[:app_id] += 1
      when 'suspended installation' then installation[:suspended_at] = '2026-01-01T00:00:00Z'
      end
      installation.to_json
    end

    post '/app/installations/:installation/access_tokens' do
      halt 404 unless params.fetch('installation').to_i == INSTALLATION_ID
      GitHubService.record_installation_request
      check_token_renewal if Abgleich.github.progress.fetch(:scans).positive?
      halt 503 if Abgleich.github.failure == 'an unavailable installation token'
      sleep 3 if Abgleich.github.failure == 'installation token timeout'
      Abgleich.github.create_installation_token.to_json
    end

    get '/installation/repositories' do
      page = params.fetch('page', '1').to_i
      GitHubService.record_repository_discovery if page == 1
      halt 503 if Abgleich.github.failure == 'discovery' || (page > 1 && Abgleich.github.failure == 'discovery page')
      halt 200, '{}' if Abgleich.github.failure == 'incomplete discovery'

      repositories, more = Abgleich.github.repositories(page)
      headers 'Link' => "<http://localhost:11001/github/installation/repositories?page=#{page + 1}>; rel=\"next\"" if more
      { repositories: }.to_json
    end

    get '/repos/:owner/:repository/issues/comments/:id' do
      GitHubService.record_comment_read
      halt 404 if Abgleich.github.failure == 'review deleted comment'
      halt 503 if Abgleich.github.failure&.delete_prefix('final authorization:') == 'an unavailable command comment'
      sleep 3 if Abgleich.github.failure == 'comment timeout'
      comment = Abgleich.github.read_comment(params.fetch('id').to_i)
      comment['updated_at'] = '2026-01-01T00:00:06Z' if Abgleich.github.failure == 'final authorization:an edited comment'
      comment.to_json
    end

    get '/repos/:owner/:repository/collaborators/:user/permission' do
      halt 503 if Abgleich.github.failure&.delete_prefix('final authorization:') == 'unavailable contributor permissions'
      permission = Abgleich.github.read_permission(params.fetch('user'))
      permission[:permission] = 'read' if Abgleich.github.failure == 'final authorization:revoked write access'
      permission.to_json
    end

    post '/repos/:owner/:repository/issues/comments/:id/reactions' do
      failure = Abgleich.github.failure
      content = JSON.parse(request.body.read).fetch('content')
      sleep 1.2 if failure == 'slow final reaction' && content != 'eyes'
      if failure == 'reaction timeout'
        sleep 3
        halt 503
      end
      halt 503 if failure == 'reaction HTTP'
      halt 201, { id: 123, content: 'heart' }.to_json if failure == 'mismatched reaction'
      halt 201, { content: }.to_json if failure == 'incomplete reaction'

      reaction, created = Abgleich.github.react_to_comment(params.fetch('id').to_i, content)
      headers primary_limit_headers(reset_in: 120) if failure == 'exhausted quota after comment feedback' && content == '+1'
      [created ? 201 : 200, reaction.to_json]
    end

    post '/repos/:owner/:repository/issues/:number/comments' do
      Abgleich.github.record_reply_request
      failure = Abgleich.github.failure
      halt 503 if failure == 'an unavailable comment publication'
      halt 201, '{' if failure == 'malformed reply'
      halt 201, '{}' if failure == 'incomplete reply'
      sleep 3 if failure == 'reply timeout'
      repository = "#{params.fetch('owner')}/#{params.fetch('repository')}"
      reply = Abgleich.github.publish_reply(repository, params.fetch('number').to_i, JSON.parse(request.body.read).fetch('body'))
      halt 503 if failure == 'lost reply response'
      reply[:issue_url] = 'http://localhost:11001/github/repos/someone/other/issues/999' if failure == 'mismatched reply'
      reply[:body] = 'different body' if failure == 'wrong reply body'
      reply.delete(:id) if failure == 'missing reply ID'
      status 201
      reply.to_json
    end

    get '/repos/:owner/:repository/issues/:number/comments' do
      page = params.fetch('page', '1').to_i
      per_page = params.fetch('per_page', '30').to_i
      halt 503 if Abgleich.github.failure == "summary comments page:#{page}"

      repository = "#{params.fetch('owner')}/#{params.fetch('repository')}"
      number = params.fetch('number')
      comments = Abgleich.github.read_discussion(repository, number.to_i)
      if page * per_page < comments.length
        url = "#{Abgleich.github.repository_url(repository)}/issues/#{number}/comments"
        headers 'Link' => "<#{url}?page=#{page + 1}&per_page=#{per_page}>; rel=\"next\""
      end
      comments = comments.slice((page - 1) * per_page, per_page).to_a.map(&:dup)
      if Abgleich.github.failure == 'summary comment wrong PR'
        comments.last[:issue_url] = 'http://localhost:11001/github/repos/someone/other/issues/999'
      end
      comments.to_json
    end

    get '/repos/:owner/:repository/pulls/:number/files' do
      page = params.fetch('page', '1').to_i
      halt 503 if Abgleich.github.failure == "summary files page:#{page}"

      repository = "#{params.fetch('owner')}/#{params.fetch('repository')}"
      files = submodule_changes(Abgleich.github.read_changed_files)
      files.each { |file| file[:patch] = GitHubRepository::Reviews::PATCH } if Abgleich.github.file_mode == 'code review'
      files.each { |file| file[:patch] = GitHubRepository::Reviews::SECURITY_PATCH } if Abgleich.github.file_mode == 'security review'
      if Abgleich.github.file_mode == 'safe security change'
        files.each { |file| file[:patch] = GitHubRepository::Reviews::SECURITY_SAFE_PATCH }
      end
      Abgleich.github.apply_collection_change
      number = params.fetch('number')
      if page * 2 < files.length
        headers 'Link' => "<#{Abgleich.github.repository_url(repository)}/pulls/#{number}/files?page=#{page + 1}>; rel=\"next\""
      end
      files.slice((page - 1) * 2, 2).to_a.to_json
    end

    post '/repos/:owner/:repository/pulls/:number/reviews' do
      payload = JSON.parse(request.body.read)
      halt 422 unless %w[COMMENT APPROVE REQUEST_CHANGES].include?(payload.fetch('event'))

      repository = "#{params.fetch('owner')}/#{params.fetch('repository')}"
      review = Abgleich.github.publish_review(repository, params.fetch('number').to_i, payload)
      halt 503 if Abgleich.github.failure == 'lost reply response'

      status 201
      (Abgleich.github.failure == 'review publication:wrong state' ? review.merge(state: 'PENDING') : review).to_json
    end

    post '/repos/:owner/:repository/issues/:number/labels' do
      halt 503 if Abgleich.github.failure == 'an unavailable label update'
      sleep 1 if Abgleich.github.failure == 'a delayed label update'
      repository = "#{params.fetch('owner')}/#{params.fetch('repository')}"
      labels = JSON.parse(request.body.read)
      result = Abgleich.github.apply_requested_labels(repository, params.fetch('number').to_i, labels)
      halt 503 if Abgleich.github.failure == 'lost label response'
      result.to_json
    end

    private

    def check_token_renewal
      failure = Abgleich.github.failure
      halt 403, stalled_renewal_body if failure == 'installation token renewal stalled'

      code, payload, response_headers = TOKEN_RENEWAL_FAILURES[failure]
      return unless code

      headers response_headers
      halt code, payload.to_json
    end

    def stalled_renewal_body
      headers 'Retry-After' => '5', 'X-RateLimit-Remaining' => '10'
      stream do |body|
        body << '{"message":'
        sleep 3
        body << '"Please try again later"}'
      end
    end

    def review_authors_response(ids)
      GitHubService.record_review_authorship_request
      response = Abgleich.github.review_authors(ids)
      case Abgleich.github.failure
      when 'review authorship:missing results' then return { data: nil }
      when 'review authorship:GraphQL errors' then return { errors: [{ message: 'Authorship unavailable' }] }
      end
      change_review_author_results(response.fetch(:data).fetch(:nodes), ids)
      response
    end

    def change_review_author_results(nodes, ids)
      case Abgleich.github.failure
      when 'review authorship:partial results' then nodes.pop
      when 'review authorship:partial second batch' then nodes.pop if ids.length < 100
      else change_review_author_identity(nodes)
      end
    end

    def change_review_author_identity(nodes)
      case Abgleich.github.failure
      when 'review authorship:null review' then nodes[-1] = nil
      when 'review authorship:missing authorship'
        nodes.first[:viewer_did_author] = true
        nodes.last.delete(:viewer_did_author)
      when 'review authorship:mismatched identity' then nodes.last[:id] = 'PRR_somewhere_else'
      when 'review authorship:duplicate identities' then nodes[-1] = nodes.first
      end
    end

    def change_status_state(repository, rechecked, failure)
      if failure&.start_with?('status settings:')
        setting = failure.delete_prefix('status settings:').to_sym
        Abgleich.github.add_repository(repository, **{ setting => false })
        Abgleich.github.fail_with(nil)
      elsif rechecked && failure&.start_with?('status authorization:')
        Abgleich.github.fail_with(failure.sub('status authorization:', 'final authorization:'))
      end
    end

    def authenticate_request
      return authenticate_app if request.path_info.start_with?('/app/')

      expected = "token #{Abgleich.github.installation_token}"
      halt 401, { message: 'Bad credentials' }.to_json unless request.env['HTTP_AUTHORIZATION'] == expected
    end

    def authenticate_app
      jwt = request.env['HTTP_AUTHORIZATION'].to_s.delete_prefix('Bearer ')
      claims, = JWT.decode(jwt, Abgleich.app_public_key, true, algorithm: 'RS256')
      halt 401 unless claims.fetch('iss') == APP_ID.to_s
    rescue JWT::DecodeError
      halt 401
    end
  end
end
