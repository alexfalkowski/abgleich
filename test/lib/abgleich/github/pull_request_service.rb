# frozen_string_literal: true

module Abgleich
  # Pull request listing uses the same authenticated fake API and failure modes.
  class GitHubService
    get '/repos/:owner/:repository/pulls' do
      GitHubService.track_scan do
        repository = "#{params.fetch('owner')}/#{params.fetch('repository')}"
        page = params.fetch('page', '1').to_i
        pulls, more = list_pull_requests(repository, page)
        failure = Abgleich.github.pull_listing_failure(repository, params['base'])
        if failure == 'temporary list'
          Abgleich.github.fail_with(nil)
          halt 503
        end
        halt 503 if failure == 'list'
        halt 503 if failure == 'pull request page' && page > 1
        if (limit = rate_limit_response(failure, repository))
          code, payload, rate_headers = limit
          headers rate_headers
          halt code, payload.to_json
        end

        halt 403, { message: 'Resource not accessible by integration' }.to_json if failure == 'permission'
        halt 200, '{' if failure == 'malformed response'
        sleep 1.1 if failure == 'slow list'
        wait_for_token_renewal(failure)
        sleep 3 if failure == 'timeout'
        headers 'Link' => "<http://localhost:11001/github/repos/#{repository}/pulls?page=#{page + 1}>; rel=\"next\"" if more
        pulls.to_json
      end
    end

    get '/repos/:owner/:repository/issues/:number' do
      repository = "#{params.fetch('owner')}/#{params.fetch('repository')}"
      number = params.fetch('number').to_i
      issue = Abgleich.github.read_issue(repository, number)
      case Abgleich.github.failure
      when 'a missing issue' then halt 404
      when 'a transferred issue' then redirect "#{Abgleich.github.repository_url('someone/other')}/issues/42", 301
      when 'an issue from another repository' then issue[:repository_url] = Abgleich.github.repository_url('someone/other')
      when 'a different issue URL' then issue[:url] = "#{issue[:repository_url]}/issues/99"
      when 'a different issue number' then issue[:number] += 1
      when 'a pull request instead of an issue' then issue[:pull_request] = {}
      end
      issue.to_json
    end

    get '/repos/:owner/:repository/pulls/:number/reviews' do
      GitHubService.record_review_history_read
      page = params.fetch('page', '1').to_i
      per_page = params.fetch('per_page', '30').to_i
      case Abgleich.github.failure
      when "review history:#{page}:null" then halt 200, 'null'
      when "review history:#{page}:empty" then halt 200, ''
      when "review history:#{page}:whitespace" then halt 200, " \n\t"
      end
      repository = "#{params.fetch('owner')}/#{params.fetch('repository')}"
      url = "#{Abgleich.github.repository_url(repository)}/pulls/#{params.fetch('number')}"
      reviews = Abgleich.github.read_reviews(url)
      headers 'Link' => "<#{url}/reviews?page=#{page + 1}&per_page=#{per_page}>; rel=\"next\"" if page * per_page < reviews.length
      reviews.slice((page - 1) * per_page, per_page).to_a.to_json
    end

    get '/repos/:owner/:repository/pulls/:number/reviews/:review_id/comments' do
      repository = "#{params.fetch('owner')}/#{params.fetch('repository')}"
      url = "#{Abgleich.github.repository_url(repository)}/pulls/#{params.fetch('number')}"
      id = params.fetch('review_id').to_i
      review = Abgleich.github.native_reviews.find { |item| item[:id] == id && item[:pull_request_url] == url }
      halt 404 unless review
      halt 503 if Abgleich.github.failure == 'saved review comments unavailable'

      if Abgleich.github.failure == 'withdraw consent during saved finding lookup'
        Abgleich.github.fail_with('final authorization:revoked write access')
      end
      review.fetch(:comments).map.with_index do |comment, index|
        comment_id = Abgleich.github.review_comment_id(id, index)
        reactions = Abgleich.github.review_comment_reactions(comment_id)
        comment.merge(id: comment_id, pull_request_review_id: id, pull_request_url: url, user: review.fetch(:user),
                      reactions: { '-1': reactions.length })
      end.to_json
    end

    get '/repos/:owner/:repository/pulls/comments/:id/reactions' do
      Abgleich.github.review_comment_reactions(params.fetch('id').to_i).to_json
    end

    private

    def check_pull_read_failure(repository, number)
      failure = Abgleich.github.pull_read_failure(repository, number)
      halt 403, { message: 'Resource not accessible by integration' }.to_json if failure == 'permission'
      return unless (limit = rate_limit_response(failure, repository))

      code, payload, rate_headers = limit
      headers rate_headers
      halt code, payload.to_json
    end

    def check_pull_request_mutation
      failure = Abgleich.github.failure
      check_graphql_refusal(failure)

      case failure
      when 'mutation HTTP' then halt 503
      when 'an unreadable change confirmation' then halt 200, '{'
      when 'no confirmation of the requested change' then halt 200, { data: { updatePullRequestBranch: nil } }.to_json
      when 'mutation timeout' then sleep 3
      end
    end

    def check_graphql_refusal(failure)
      case failure
      when 'GraphQL 403 secondary limit'
        halt 403, { errors: [{ message: 'Request forbidden' }, { message: 'You have exceeded a secondary rate limit' }] }.to_json
      when 'GraphQL secondary limit with retry timing'
        headers 'Retry-After' => '30'
        halt 200, { errors: [{ message: 'You have exceeded a secondary rate limit' }] }.to_json
      when 'GraphQL 200 permission error', 'GraphQL 403 permission error'
        status = failure == 'GraphQL 200 permission error' ? 200 : 403
        halt status, { errors: [{ message: 'Resource not accessible by integration' }] }.to_json
      end
    end

    def review_thread_response(query, variables)
      case query
      when /query PullRequestReviewThreads/
        list_thread_response(variables.fetch('id'), variables['after'])
      when /query PullRequestReviewThread/
        halt Abgleich.github.review_thread_node(variables.fetch('id')).to_json
      when /mutation ResolveReviewThread/
        resolve_thread_response(variables.fetch('input').fetch('threadId'))
      end
    end

    def list_thread_response(id, after)
      page = Abgleich.github.review_thread_page(id, after)
      sleep 1.8 if after.nil? && Abgleich.github.thread_failure == 'slow listings'
      sleep 4 if Abgleich.github.record_slow_thread_page(id, after)
      halt page.to_json
    end

    def resolve_thread_response(id)
      result = Abgleich.github.resolve_review_thread(id)
      halt 503 if Abgleich.github.thread_failure == 'lost response'

      halt result.to_json
    end

    def list_pull_requests(repository, page)
      check_cleanup_pull_listing
      options = { sort: 'created', direction: 'desc', state: 'open' }
      options.merge!(params.to_h.slice('sort', 'direction', 'state', 'head', 'base').transform_keys(&:to_sym))
      change_cleanup_pull_filters(options) if options[:state] == 'open' && (options[:base] || options[:head])
      pulls, more = Abgleich.github.list(page, repository, **options)
      Abgleich.github.wait_for_pull_listing
      [cleanup_pull_snapshots(pulls), more]
    end

    def change_cleanup_pull_filters(options)
      case Abgleich.github.cleanup_mode
      when 'null PR recheck' then halt 200, 'null'
      when 'ignored state filter' then options[:state] = 'all'
      when 'ignored base filter' then options.delete(:base)
      when 'ignored head filter' then options.delete(:head)
      end
    end

    def check_cleanup_pull_listing
      mode = Abgleich.github.cleanup_mode
      case params['state']
      when 'open' then halt 503 if mode == 'open PR unavailable'
      when 'all' then check_cleanup_history(mode)
      end
    end

    def check_cleanup_history(mode)
      halt 200, 'null' if mode == 'null history'
      branch = params.fetch('head').partition(':').last
      halt 503 if mode == "history unavailable:#{branch}"
      Abgleich.github.reopen_cleanup_pull if mode == 'reopened PR'
    end

    def cleanup_pull_snapshots(pulls)
      mode = Abgleich.github.cleanup_mode
      return pulls unless !pulls.empty? && mode&.start_with?('missing PR', 'wrong PR')
      return pulls if mode == 'missing PR recheck revision' && pulls.first[:state] != 'open'

      snapshots = JSON.parse(pulls.to_json, symbolize_names: true)
      change_cleanup_pull_snapshot(snapshots.first, mode)
      snapshots
    end

    def change_cleanup_pull_snapshot(pull, mode)
      pull[:head].delete(:sha) if mode.start_with?('missing PR')
      pull[:base][:repo][:full_name] = 'someone/other' if mode == 'wrong PR repository'
      pull[:head][:ref] = 'different-branch' if mode == 'wrong PR history branch'
    end
  end
end
