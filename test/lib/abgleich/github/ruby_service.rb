# frozen_string_literal: true

module Abgleich
  class GitHubRepository
    PATCHLESS_CHANGES = {
      ['unchanged rename', 'main.go'] => { filename: 'renamed.go', previous_filename: 'main.go', status: 'renamed' },
      ['changed rename', 'main.go'] => { filename: 'renamed.go', previous_filename: 'main.go', status: 'renamed' },
      ['mode change', 'main.go'] => { status: 'modified' },
      ['binary to text', 'main.go'] => { status: 'modified' },
      ['added empty file', 'test.go'] => { filename: '.keep', status: 'added' },
      ['empty file unavailable', 'test.go'] => { filename: '.keep', status: 'added' },
      ['removed empty file', 'test.go'] => { filename: '.keep', status: 'removed' },
      ['nonempty addition', 'test.go'] => { status: 'added' },
      ['nonempty deletion', 'test.go'] => { status: 'removed' },
      ['unknown line counts', 'main.go'] => { changes: nil }
    }.freeze

    def record_gem_request(path, authorization)
      @mutex.synchronize do
        requests = @state[:gem_requests] ||= []
        requests << { path:, authorization: }
        requests.length
      end
    end

    def gem_requests
      @mutex.synchronize { @state.fetch(:gem_requests, []).dup }
    end

    def source_project_patch(path)
      return "@@ -1,2 +1,2 @@\n # Quickstart\n-Check the result.\n+Worker() always returns true.\n" if path == 'README.md'
      return Reviews::PATCH if file_mode == 'doc review'
      return File.read('fixtures/review_test.patch') if path == 'worker_test.go'

      if file_mode == 'fixed follow-up'
        return Reviews::PATCH unless path == 'worker.go'

        return "@@ -3 +3 @@\n-func Worker() bool { return false }\n+func Worker() bool { return true }\n"
      end

      return summary_patch(path) unless path == 'lib/worker.rb'

      "@@ -1,2 +1,2 @@\n # ruby-repository-context\n-def worker = true\n+def worker = false\n"
    end

    def source_project_change(file)
      metadata = PATCHLESS_CHANGES[[file_mode, file[:filename]]]
      return file unless metadata

      file.except(:patch).merge(additions: 0, deletions: 0, changes: 0).merge(metadata).compact
    end
  end

  class GitHubService
    RUBY_GEM_FIXTURES = { 'Ruby invalid archive' => 'invalid.gem', 'Ruby symlink' => 'symlink.gem',
                          'Ruby hardlink' => 'hardlink.gem', 'Ruby duplicate archive entry' => 'duplicate.gem',
                          'Ruby highly compressed archive' => 'expanded.gem', 'Ruby expansion during listing' => 'expanded.gem',
                          'Ruby oversized requested file' => 'oversized_source.gem', 'Ruby excess data after archive end' => 'trailing.gem',
                          'Ruby corrupt compression trailer' => 'corrupt.gem', 'Ruby repeated archive lookup' => 'repeated_expansion.gem',
                          'Ruby large unrelated file' => 'large.gem' }.freeze
    RUBY_LOCK_CHECKSUMS = RUBY_GEM_FIXTURES.transform_values { |filename| Digest::SHA256.file("fixtures/#{filename}").hexdigest }
                                           .merge('Ruby lock checksum mismatch' => '0' * 64, 'Ruby invalid checksum' => 'invalid').freeze
    RUBY_REGISTRY_CHECKSUM_ONLY = ['Ruby registry checksum only', 'Ruby oversized download',
                                   'Ruby download without a size', 'Ruby oversized metadata'].freeze

    private

    def source_project_paths(revision)
      return [GitHubRepository::Releases::RELEASE_PATH] if Abgleich.github.release_manifest(revision)

      if Abgleich.github.failure == 'source spread across nested directories'
        return %w[main.go worker.go test.go helpers helpers/nested helpers/nested/guard.go helpers/nested/deeper
                  helpers/nested/deeper/guard.go helpers-other helpers-other/guard.go go.mod go.sum]
      end

      source_language_paths(revision)
    end

    def source_language_paths(revision)
      go = review_source_paths(%w[main.go worker.go test.go helpers helpers/guard.go go.mod go.sum], revision)
      go |= Abgleich.github.summary_paths if ['large review', 'test review', 'doc review', 'quickstart'].include?(Abgleich.github.file_mode)
      ruby = %w[lib/worker.rb Gemfile Gemfile.lock features/worker.feature features/step_definitions/worker_steps.rb]
      return ruby if Abgleich.github.file_mode == 'Ruby'

      Abgleich.github.file_mode == 'mixed' ? go + ruby : go
    end

    def review_source_paths(paths, revision)
      mode = Abgleich.github.file_mode
      return paths unless ['unchanged rename', 'changed rename', 'added empty file', 'removed empty file',
                           'nonempty addition', 'nonempty deletion'].include?(mode)

      head = revision == Abgleich.github.pull_state('contribution').dig(:head, :sha)
      case [mode, head]
      when ['unchanged rename', true], ['changed rename', true] then paths.map { |path| path == 'main.go' ? 'renamed.go' : path }
      when ['added empty file', true], ['removed empty file', false] then paths + ['.keep']
      when ['nonempty addition', false], ['nonempty deletion', true] then paths - ['test.go']
      else paths
      end
    end

    def source_project_mode(path, revision)
      return '120000' if Abgleich.github.failure == 'source behind a symbolic link' && path == 'helpers/guard.go'
      return '100644' unless path == 'main.go' && Abgleich.github.file_mode == 'mode change'

      revision == Abgleich.github.pull_state('contribution').dig(:head, :sha) ? '100755' : '100644'
    end

    def source_project_content(filename, revision)
      case filename
      when 'worker_test.go' then "package worker\nimport \"testing\"\nfunc TestWorker(t *testing.T) { Worker() }\n"
      when 'README.md' then "# Quickstart\nWorker() always returns true.\n"
      when 'lib/worker.rb', 'features/step_definitions/worker_steps.rb' then "# ruby-repository-context\ndef worker = false\n"
      when 'features/worker.feature' then "Feature: Worker behavior\n  Scenario: Successful work\n    Then work succeeds\n"
      when 'Gemfile' then "source 'https://rubygems.org'\ngem 'example'\n"
      when 'Gemfile.lock' then ruby_lockfile
      else source_go_content(filename, revision)
      end
    end

    def source_go_content(filename, revision)
      return Abgleich.github.release_manifest(revision) if filename == GitHubRepository::Releases::RELEASE_PATH
      return '' if filename == '.keep'
      return "\x00binary" if binary_base_file?(filename, revision)

      filename = 'main.go' if filename == 'renamed.go' && Abgleich.github.file_mode == 'unchanged rename'
      result = fixed_worker?(filename, revision) ? 'true' : 'false'
      "package worker\n// complete-file-context for #{filename}\nfunc Worker() bool { return #{result} }\n"
    end

    def binary_base_file?(filename, revision)
      filename == 'main.go' && Abgleich.github.file_mode == 'binary to text' &&
        revision == Abgleich.github.pull_state('contribution').dig(:base, :sha)
    end

    def fixed_worker?(filename, revision)
      filename == 'worker.go' && Abgleich.github.file_mode == 'fixed follow-up' && ['c' * 40, 'e' * 40].include?(revision)
    end

    def ruby_lockfile
      lock = File.read('fixtures/Gemfile.lock')
      checksum = RUBY_LOCK_CHECKSUMS[Abgleich.github.failure]
      return lock.gsub(/sha256=[a-f0-9]+/, "sha256=#{checksum}") if checksum
      return lock.split('CHECKSUMS').first if RUBY_REGISTRY_CHECKSUM_ONLY.include?(Abgleich.github.failure)

      case Abgleich.github.failure
      when 'Ruby private registry' then lock.sub('https://rubygems.org/', 'https://private.invalid/')
      when 'Ruby Git dependency' then lock.sub('GEM', 'GIT')
      when 'Ruby duplicate dependency' then lock.sub('    example (1.2.3)', "    example (1.2.3)\n    example (1.2.3)")
      else lock
      end
    end
  end
end
