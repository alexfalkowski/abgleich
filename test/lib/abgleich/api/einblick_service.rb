# frozen_string_literal: true

module Abgleich
  # The fake Einblick API shares the existing harness listener.
  class EinblickService < Nonnative::HTTPService
    LONG_ERROR = "credential file could not be opened: #{'x' * 600}".freeze

    post '/einblick.v1.Service/ListLogs' do
      halt 401 unless request.env['HTTP_AUTHORIZATION'] == 'Bearer nonnative-einblick-token'
      halt 415 unless request.media_type == 'application/pbjson'
      halt 406 unless request.env['HTTP_ACCEPT'] == 'application/pbjson'

      query = JSON.parse(request.body.read)
      Abgleich.github.record_release_telemetry(query)
      mode = Abgleich.github.release_telemetry
      halt 401 if mode == 'token rejected'
      halt 503 if mode == 'unavailable'
      content_type 'application/pbjson'
      halt 200, '{' if mode == 'malformed page'
      if query.key?('pageToken')
        sleep 3 if mode == 'stalled continuation'
        halt 200, '{' if mode == 'malformed continuation'
      end
      Abgleich.github.set_collaborator('maintainer', id: 77, permission: 'read') if mode == 'permission revoked'

      halt 200, '{}' if mode == 'empty page'

      page = release_page(query, mode)
      if query.key?('severity')
        page.fetch(:logs).select! { |log| log.dig(:record, :severityNumber) == "SEVERITY_NUMBER_#{query.fetch('severity')}" }
      end
      page.to_json
    end

    private

    def release_page(query, mode)
      older = release_log(1, '1.33.0', 'older-version-sensitive-text')
      page = { logs: [older] }
      page[:effectiveStartTime] = '2026-01-01T00:00:06Z' if mode == 'partial'
      return large_error_page(query) if mode == 'repeated and large errors'
      return release_continuation(page, query) if ['five pages', 'stalled continuation', 'malformed continuation'].include?(mode)

      page[:logs].concat(current_version_logs(mode)) unless mode == 'older version'
      page
    end

    def large_error_page(query)
      first = release_log(11, '1.34.0', "first failure #{'a' * 9000}")
      return { logs: [configuration_error, first], nextPageToken: '2' } unless query.key?('pageToken')

      second = release_log(12, '1.34.0', "second failure #{'b' * 9000}")
      last = release_log(14, '1.34.0', 'last failure')
      { logs: [configuration_error.merge(id: '13'), second, last] }
    end

    def release_continuation(page, query)
      number = Integer(query.fetch('pageToken', '1'))
      return page.merge(logs: [release_log(15, '1.34.0', LONG_ERROR)]) if number == 5

      logs = [release_log(10 + number, '1.34.0', "worker error on page #{number}")]
      logs.unshift(*page.fetch(:logs), configuration_error) if number == 1
      page.merge(logs:, nextPageToken: (number + 1).to_s)
    end

    def current_version_logs(mode)
      return [release_log(2, '1.34.0', 'startup failed')] unless mode == 'matching version'

      [configuration_error, release_log(3, '1.34.0', 'configuration'),
       release_log(4, '1.34.0', 'excluded-warning-text', severity: 'WARN'),
       release_log(5, '1.34.0', 'excluded-fatal-text', severity: 'FATAL')]
    end

    def configuration_error
      failure = release_log(2, '1.34.0', 'configuration rejected')
      detail = 'unknown field queries.concurrency'
      failure[:record][:attributes] = [{ key: 'error', value: { stringValue: detail } }]
      failure
    end

    def release_log(id, version, message, severity: 'ERROR')
      attributes = { 'service.name' => 'einblick', 'service.version' => version }.map do |key, value|
        { key:, value: { stringValue: value } }
      end
      { id: id.to_s, eventTime: '2026-01-01T00:00:07Z',
        record: { severityNumber: "SEVERITY_NUMBER_#{severity}", body: { stringValue: message } }, resource: { resource: { attributes: } } }
    end
  end
end
