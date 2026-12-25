# frozen_string_literal: true

module Abgleich
  class GitHubRepository
    # Comment history, changed files, and concurrent GitHub changes for summaries.
    module Summaries
      def publish_reply(repository, number, body)
        @mutex.synchronize do
          id = 10_000 + @state[:replies].length
          reply = { id:, body:,
                    issue_url: "#{repository_url(repository)}/issues/#{number}",
                    html_url: "https://github.com/#{repository}/pull/#{number}#issuecomment-#{id}",
                    user: { id: 9000, login: 'abgleich[bot]', type: 'Bot' }, performed_via_github_app: { id: APP_ID },
                    created_at: Time.now.utc.iso8601, updated_at: Time.now.utc.iso8601 }
          @state[:comments][id] = { comment: reply, reactions: {} }
          @state[:replies].push(reply).last
        end
      end

      def issue_comments(repository, number)
        @mutex.synchronize do
          url = "#{repository_url(repository)}/issues/#{number}"
          entries = @state[:comments].values.reject { |entry| entry[:permission] && @state[:failure] == 'review deleted comment' }
          entries.map { |entry| entry[:comment] }.select { |comment| comment[:issue_url] == url }
        end
      end

      def file_mode=(mode)
        @mutex.synchronize do
          @state[:file_mode] = mode
          count = { 'many files' => 21, 'large review' => 107, 'mixed patches' => 4, 'removed binary file' => 4,
                    'missing patches with binary file' => 4, 'no changed files' => 0, 'Ruby' => 1, 'mixed' => 2, 'quickstart' => 1 }[mode]
          @state[:pulls].each_value { |pull| pull[:changed_files] = count } if count
          @state[:pulls].each_value { |pull| pull.delete(:changed_files) } if mode == 'missing file count'
        end
      end

      def file_mode
        @mutex.synchronize { @state[:file_mode] }
      end

      def summary_files
        summary_paths.map do |path|
          file = { filename: path, status: 'modified', additions: 1, deletions: 1, changes: 2,
                   sha: Digest::SHA1.hexdigest(path), patch: source_project_patch(path) }
          apply_summary_file_change(file)
        end
      end

      def summary_paths
        paths = { 'Ruby' => %w[lib/worker.rb], 'mixed' => %w[main.go lib/worker.rb], 'test review' => %w[main.go worker.go worker_test.go],
                  'ci workflow' => %w[.circleci/config.yml Makefile scripts/coverage-workspace], 'quickstart' => %w[README.md],
                  'doc review' => %w[main.go worker.go README.md] }.fetch(file_mode, %w[main.go worker.go test.go])
        paths += (4..{ 'many files' => 21, 'large review' => 107 }.fetch(file_mode, 3)).map { |number| "file#{number}.go" }
        paths << 'image.png' if ['mixed patches', 'removed binary file', 'missing patches with binary file'].include?(file_mode)
        paths.pop if file_mode == 'incomplete file list'
        # An empty list must not substitute for an absent file count.
        ['missing file count', 'no changed files'].include?(file_mode) ? [] : paths
      end

      def apply_summary_file_change(file)
        case [file_mode, file[:filename]]
        when ['removed file', 'main.go'], ['removed binary file', 'image.png'] then file[:status] = 'removed'
        when ['renamed review file', 'main.go'] then file.merge!(filename: 'renamed.go', previous_filename: 'main.go', status: 'renamed')
        when ['missing file name', 'test.go'] then file.delete(:filename)
        when ['duplicate file', 'test.go'] then file[:filename] = 'main.go'
        end
        file[:patch] = nil if file[:filename] == 'image.png'
        source_project_change(file)
      end

      def summary_patch(path)
        return nil if ['missing patch', 'missing patches with binary file'].include?(file_mode)
        return "@@ -1,2 +0,0 @@\n-package worker\n-old\n" if file_mode == 'removed file' && path == 'main.go'

        case file_mode
        when 'many patches'
          patch = path == 'test.go' ? 'withheld-source' * 400 : 'x' * 6000
          "#{patch}#{path}-patch-end"
        when 'large patch' then "#{'withheld-source' * 1000}#{path}-patch-end"
        else "@@ -1,2 +1,2 @@\n package worker\n-old\n+new\n"
        end
      end

      def collection_change=(mode)
        @mutex.synchronize { @state[:collection_change] = mode }
      end

      def apply_collection_change
        mode = @mutex.synchronize { @state.delete(:collection_change) }

        if mode.respond_to?(:call)
          mode.call
        elsif mode&.start_with?('review:')
          change_review_state(mode.delete_prefix('review:'))
        elsif mode
          change_summary_state(mode)
        end
      end

      def change_summary_state(mode, revision: 'd' * 40)
        @mutex.synchronize do
          if ['head changed', 'base changed'].include?(mode)
            pull = @state[:pulls].values.find { |item| item.dig(:head, :ref) == 'contribution' }
            pull.fetch(mode.split.first.to_sym)[:sha] = revision
          else
            change_summary_authorization(mode)
          end
        end
      end

      def change_summary_authorization(mode)
        entry = @state[:comments].values.find { |comment| comment[:permission] }
        case mode
        when 'permission revoked' then entry[:permission] = 'read'
        when 'request edited' then entry[:comment][:updated_at] = '2026-01-01T00:00:06Z'
        when 'request identity changed' then entry[:comment].merge!(created_at: '2026-01-01T00:00:04Z', updated_at: '2026-01-01T00:00:04Z')
        when 'topic removed' then @state[:repositories].each_value { |repository| repository[:topics] = [] }
        end
      end
    end
  end
end
