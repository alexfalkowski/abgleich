# frozen_string_literal: true

require 'json'
require 'digest'

require 'abgleich/github/repository/discovery'
require 'abgleich/github/repository/pull_requests'
require 'abgleich/github/repository/rebasing'
require 'abgleich/github/repository/dependabot'
require 'abgleich/github/repository/automation'
require 'abgleich/github/repository/commands'
require 'abgleich/github/repository/summaries'
require 'abgleich/github/repository/reviews'
require 'abgleich/github/repository/threads'
require 'abgleich/github/repository/cleanup'
require 'abgleich/github/repository/branches'
require 'abgleich/github/repository/checks'
require 'abgleich/github/repository/releases'

module Abgleich
  # Shared state for the fake GitHub REST and GraphQL API.
  class GitHubRepository
    DEFAULT_REPOSITORY = 'alexfalkowski/infraops'

    include Discovery
    include PullRequests
    include Rebasing
    include Dependabot
    include Automation
    include Commands
    include Summaries
    include Reviews
    include Threads
    include Cleanup
    include Branches
    include Checks
    include Releases

    attr_reader :raced_sha

    def initialize
      @mutex = Mutex.new
      reset
    end

    def reset
      @mutex.synchronize do
        @generation = (@generation || 0) + 1
        @state = { failure: nil, scans: 0, pagination: false, pulls: {}, behind: {}, original: {}, updates: [], details: Hash.new(0),
                   repositories: {}, repository_failures: {}, repository_pagination: false, discovery_complete: false, request_paths: {},
                   login: 'alexfalkowski', listed: {}, automation_pagination: false, statuses: {}, checks: {}, ci_pages: false,
                   file_mode: nil, branches: {}, commits: {}, deletions: [], branch_pages: false, branch_listed: {}, cleanup_mode: nil,
                   trace_ids: [], token_requests: 0, token_lifetime: 3600, comments: {}, replies: [], reply_requests: 0, label_requests: 0 }
        @state[:repositories][DEFAULT_REPOSITORY] = repository_data(DEFAULT_REPOSITORY)
        @raced_sha = nil
      end
    end

    def progress
      @mutex.synchronize do
        { scans: @state[:scans], updates: @state[:updates].length, actions: @state[:pulls].values.sum { |pull| pull[:actions].length } }
      end
    end

    def fail_repository(repository, failure)
      @mutex.synchronize { @state[:repository_failures][repository] = failure }
    end

    def fail_pull_read(repository, number, failure)
      @mutex.synchronize { (@state[:pull_read_failures] ||= {})[[repository, number]] = failure }
    end

    def pull_read_failure(repository, number)
      @mutex.synchronize { @state.dig(:pull_read_failures, [repository, number]) }
    end

    def exhaust_repository_quota(repository, headers)
      @mutex.synchronize do
        @state[:repository_failures][repository] = 'secondary rate limit with exhausted quota'
        (@state[:quota_headers] ||= {})[repository] = headers
      end
    end

    def quota_headers(repository)
      @mutex.synchronize { @state.dig(:quota_headers, repository) || { 'X-RateLimit-Remaining' => '0' } }
    end

    def fail_with(failure)
      @mutex.synchronize { @state[:failure] = failure }
    end

    def failure(repository = nil)
      @mutex.synchronize { @state[:repository_failures][repository] || @state[:failure] }
    end

    def pull_listing_failure(repository, base)
      @mutex.synchronize do
        failures = @state[:repository_failures]
        failure = failures[repository] || @state[:failure]
        return 'secondary rate limit without metadata' if failure == "throttled PR check:#{base}"
        return failure unless failure == 'one secondary rate limit'

        failures.delete(repository)
        'secondary rate limit'
      end
    end

    def request_paths_for(request_id)
      @mutex.synchronize { @state[:request_paths].fetch(request_id, []).dup }
    end

    def requested_path?(path)
      @mutex.synchronize { @state[:request_paths].each_value.any? { |paths| paths.any?(path) } }
    end

    def trace_ids
      @mutex.synchronize { @state[:trace_ids].uniq }
    end

    def record_request(request_id, path, traceparent)
      @mutex.synchronize do
        (@state[:request_paths][request_id] ||= []) << path if request_id
        @state[:trace_ids] << traceparent.to_s.split('-')[1]
      end
    end

    # Pause selected API calls and let the test observe arrival before continuing.
    def with_paused_requests(*requests)
      gates = requests.to_h { |request| [request, [Queue.new, Queue.new]] }
      @mutex.synchronize { @state[:request_gates] = gates }
      yield
    ensure
      @mutex.synchronize { @state.delete(:request_gates) }
      gates.each_value { |_arrival, release| release.close }
    end

    def wait_for_paused_request(*request)
      arrival, = @mutex.synchronize { @state.fetch(:request_gates).fetch(request) }
      raise "GitHub did not receive #{request.join(' ')}" unless arrival.pop(timeout: 5)
    end

    def read_comment(id)
      pause_request(:comment, id)
      comment(id)
    end

    def set_collaborator(login, id:, permission:)
      @mutex.synchronize { (@state[:collaborators] ||= {})[login] = { permission:, user: { id:, login: } } }
    end

    def read_permission(login)
      pause_request(:permission, login)
      collaborator = @mutex.synchronize { @state.dig(:collaborators, login)&.dup }
      collaborator || comment_permission(login)
    end

    def read_discussion(repository, number)
      pause_request(:discussion, number)
      issue_comments(repository, number)
    end

    def change_pull_description(branch, body)
      @mutex.synchronize { pull_for_branch(branch)[:body] = body }
    end

    def read_issue(repository, number)
      pause_request(:issue)
      url = repository_url(repository)
      { id: 123, number:, url: "#{url}/issues/#{number}", repository_url: url,
        title: 'FEATURE-5: Share browser sessions', body: "### Expected Behavior\nLogout invalidates every copy.\nRefs #99" }
    end

    def read_changed_files
      pause_request(:changed_files)
      release_files || summary_files
    end

    def repository_url(repository)
      "#{Abgleich.config.github.client.endpoint}repos/#{repository}"
    end

    def read_reviews(pull_url)
      pause_request(:reviews)
      native_reviews.select { |review| review[:pull_request_url] == pull_url }
    end

    def apply_requested_labels(repository, number, labels)
      pause_request(:label, number)
      request_labels(repository, number, labels)
    end

    private

    def pull_for_branch(branch)
      @state[:pulls].values.find { |pull| pull.dig(:head, :ref) == branch }
    end

    def pause_request(*request)
      arrival, release = @mutex.synchronize { @state.dig(:request_gates, request) }
      return unless arrival

      arrival.push(true)
      release.pop(timeout: 5)
    end

    def discovered?(pull)
      @state[:discovery_complete] && @state[:listed][pull.dig(:base, :repo, :full_name)]
    end

    def mutation_failure(pull, operation = :updatePullRequestBranch)
      failure = @state[:repository_failures][pull.dig(:base, :repo, :full_name)] || @state[:failure]

      case failure
      when 'graphql rate limit' then { errors: [{ type: 'RATE_LIMITED', message: 'Quota exhausted' }] }
      when 'graphql secondary limit' then { errors: [{ message: 'You have exceeded a secondary rate limit' }] }
      when 'a partially rejected change'
        { data: { operation => { pullRequest: { id: pull[:node_id] } } }, errors: [{ message: 'Mutation failed' }] }
      when 'a change confirmation for another pull request' then { data: { operation => { pullRequest: { id: 'another-pull-request' } } } }
      when 'a rejected change', "conflict:#{pull.dig(:head, :ref)}" then { errors: [{ message: 'Cannot mutate pull request' }] }
      end
    end
  end
end
