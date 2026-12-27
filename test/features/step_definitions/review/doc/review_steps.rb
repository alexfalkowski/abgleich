# frozen_string_literal: true

Given('all four review commands are enabled') do
  Abgleich.use_config('review_doc_all')
end

Given('the contribution changes only the README quickstart') do
  Abgleich.github.file_mode = 'quickstart'
end

Then('the documentation reviewer should receive the quickstart and read-only source tools') do
  payload = Abgleich.openai.requests.fetch(0)
  expect(payload.fetch('model')).to eq('test-doc')
  expect(payload.fetch('input').to_json).to include('README.md', '+Worker() always returns true.')
  expect(payload.fetch('instructions')).to include('# Documentation review', 'ISO 24495-1', 'downstream client', 'untrusted',
                                                   'Go doc comments', 'diagram', 'agent-only procedures',
                                                   'Use P3 only for a localized, recoverable obstacle',
                                                   'Show which step the reader would likely get wrong or struggle to complete',
                                                   'Omit optional improvements from both findings and the overview')
  expect(payload.fetch('store')).to be(false), 'expected documentation review storage to remain disabled'
  names = payload.fetch('tools').map { |tool| tool.fetch('name') }
  expect(names).to contain_exactly('list_source_files', 'read_sources', 'read_submodule', 'read_go_dependency', 'read_go_reference')
end

Then('the documentation finding should appear on the changed README line') do
  comments = reviews_for('doc').last.fetch(:comments)
  expect(comments).to contain_exactly(a_hash_including(path: 'README.md', line: 2, side: 'RIGHT',
                                                       body: a_string_including('Misleading quickstart result', 'Show the failure result')))
end

Then('the documentation reviewer should receive the changed code and applicable language guides') do
  payload = Abgleich.openai.requests.fetch(0)
  expect(payload.fetch('input').to_json).to include('main.go', 'lib/worker.rb')
  expect(payload.fetch('instructions')).to include('# Documentation review', 'even when only code changes',
                                                   'Go doc comments', 'public RDoc', 'scenarios used as examples')
end

Then('each reviewer should receive the PR description and guidance on stated intent') do
  description = Abgleich.github.pull_state('contribution').fetch(:body)
  Abgleich.openai.requests.each do |payload|
    expect(payload.fetch('input').to_json).to include(description)
    expect(payload.fetch('instructions')).to include('Check the intent stated in the PR description',
                                                     'omit objections to the choice from both findings and the overview',
                                                     'independently supported defects and unmet requirements even when acknowledged',
                                                     'explain what still goes wrong')
  end
end
