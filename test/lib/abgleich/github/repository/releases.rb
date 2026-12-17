# frozen_string_literal: true

module Abgleich
  class GitHubRepository
    module Releases
      RELEASE_SHA = 'e' * 40
      RELEASE_PARENT = 'f' * 40
      RELEASE_PATH = 'area/apps/apps.hjson'
      RELEASE_APPLICATIONS = {
        'einblick' => %w[1.33.0 1.34.0],
        'abgleich' => %w[1.38.0 1.39.0],
        'standort' => %w[3.3.0 3.4.0]
      }.freeze

      def add_release(application, repository:, merged:, change:)
        add_pull('release', repository:, auto_merge: false)
        @mutex.synchronize do
          pull = @state[:pulls].fetch([repository, 1])
          pull.merge!(state: 'closed', merged: true, merge_commit_sha: RELEASE_SHA, merged_at: '2026-01-01T00:00:00Z') if merged
          @state[:release] = { application:, change: }
          @state[:commits][[repository, RELEASE_SHA]] = {
            sha: RELEASE_SHA, parents: [{ sha: RELEASE_PARENT }], commit: { committer: { date: '2026-01-01T00:00:00Z' } }
          }
          pull[:changed_files] = 1
        end
      end

      def release_files
        @mutex.synchronize do
          release = @state[:release]
          next unless release
          if release[:change] == 'none'
            next [{ filename: 'README.md', status: 'modified', additions: 1, deletions: 1, patch: "@@ -1 +1 @@\n-old\n+new" }]
          end

          [{ filename: RELEASE_PATH, status: 'modified' }]
        end
      end

      def release_manifest(revision)
        @mutex.synchronize do
          release = @state[:release]
          next unless release && [RELEASE_PARENT, RELEASE_SHA].include?(revision)

          versions = RELEASE_APPLICATIONS.fetch(release[:application])
          merged = revision == RELEASE_SHA
          version = merged ? versions.last : versions.first
          other_version = merged && release[:change] == 'ambiguous' ? '7.1.0' : '7.0.0'
          format(File.read('fixtures/release_apps.hjson'), application: release[:application], version:, other_version:)
        end
      end

      def replace_release_revision
        @mutex.synchronize { @state[:pulls].fetch([DEFAULT_REPOSITORY, 1])[:merge_commit_sha] = 'd' * 40 }
      end

      def pulumi_update
        { id: 401, name: 'apps/prod - Update', head_sha: RELEASE_SHA,
          status: 'completed', conclusion: 'success', started_at: '2026-01-01T00:00:01Z', completed_at: '2026-01-01T00:00:05Z',
          app: { id: 15_540, slug: 'pulumi' }, details_url: 'https://app.pulumi.com/alexfalkowski/apps/prod/updates/401' }
      end

      def circleci_update(state, sha: RELEASE_SHA)
        { id: 501, context: 'ci/circleci: apps_update', state:, updated_at: '2026-01-01T00:00:06Z', creator: { id: 676_531 },
          url: "http://localhost:11001/github/repos/#{DEFAULT_REPOSITORY}/statuses/#{sha}",
          target_url: 'https://circleci.com/gh/alexfalkowski/infraops/952' }
      end

      def set_release_evidence(checks: [], statuses: [])
        @mutex.synchronize do
          @state[:checks][RELEASE_SHA] = checks
          @state[:statuses][RELEASE_SHA] = statuses
        end
      end

      def on_release_status=(handler)
        @mutex.synchronize { @state[:on_release_status] = handler }
      end

      def observe_release_status(sha)
        return unless sha == RELEASE_SHA

        handler = @mutex.synchronize { @state.delete(:on_release_status) }
        handler&.call
      end

      def release_telemetry=(mode)
        @mutex.synchronize { @state[:release_telemetry] = mode }
      end

      def release_telemetry
        @mutex.synchronize { @state[:release_telemetry] }
      end

      def record_release_telemetry(request)
        @mutex.synchronize { (@state[:release_telemetry_requests] ||= []) << request }
      end

      def release_telemetry_requests
        @mutex.synchronize { @state.fetch(:release_telemetry_requests, []).dup }
      end
    end
  end
end
