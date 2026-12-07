# frozen_string_literal: true

module Abgleich
  # Branch endpoints extend the existing independent fake GitHub API.
  class GitHubService
    get '/repos/:owner/:repository/branches' do
      repository = "#{params.fetch('owner')}/#{params.fetch('repository')}"
      page = params.fetch('page', '1').to_i
      halt 503 if Abgleich.github.failure(repository) == 'branch list'
      branches, more = Abgleich.github.branches(repository, page)
      headers 'Link' => "<http://localhost:11001/github/repos/#{repository}/branches?page=#{page + 1}>; rel=\"next\"" if more
      branches.to_json
    end

    get '/repos/:owner/:repository/branches/*' do
      repository = "#{params.fetch('owner')}/#{params.fetch('repository')}"
      branch = params.fetch('splat').first
      sleep 1.1 if Abgleich.github.cleanup_mode == 'slow branch'
      check_branch_recheck_failure(repository, branch)
      Abgleich.github.cleanup_branch(repository, branch).to_json
    end

    get '/repos/:owner/:repository/commits/:sha' do
      repository = "#{params.fetch('owner')}/#{params.fetch('repository')}"
      sleep 1.1 if Abgleich.github.cleanup_mode == 'slow commit'
      Abgleich.github.cleanup_commit(repository, params.fetch('sha')).to_json
    end

    private

    def branch_deletion_response(input)
      branch = input.fetch('refUpdates').first.fetch('name').delete_prefix('refs/heads/')
      halt 503 if Abgleich.github.cleanup_mode == "delete HTTP:#{branch}"

      Abgleich.github.delete_branch(input)
    end

    def check_branch_recheck_failure(repository, branch)
      mode = Abgleich.github.cleanup_mode
      halt 200, '{' if mode == 'malformed branch'
      halt 204 if mode == 'no branch content'

      prefix = "branch recheck:#{branch}:"
      return unless mode&.start_with?(prefix)

      failure = mode.delete_prefix(prefix)
      halt 403, { message: 'Resource not accessible by integration' }.to_json if failure == 'permission'

      code, payload, rate_headers = rate_limit_response(failure, repository)
      headers rate_headers
      halt code, payload.to_json
    end
  end
end
