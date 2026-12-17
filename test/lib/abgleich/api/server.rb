# frozen_string_literal: true

module Abgleich
  # Independent fake APIs share one listener and the existing Nonnative lifecycle.
  class APIServer < Nonnative::HTTPServer
    def initialize(service)
      github = GitHubService.new
      super({ '/' => github, '/github' => github, '/openai' => OpenAIService.new, '/openai-secondary' => OpenAIService.new,
              '/einblick' => EinblickService.new, '/modules' => ModuleService.new, '/rubygems' => GemService.new }, service)
    end
  end
end
