# Accepted design for the project workflow

Part of the [accepted-design index](../accepted-design.md).

## Worker behavior tests

Ruby Cucumber and Nonnative own worker behavior coverage. Keep `main_test.go`
as the standard `app.Run` launcher, without synthetic jobs or test-only startup
switches. Exercise the worker against independent fake GitHub and OpenAI APIs
on the shared local listener with disposable test credentials. The harness
never mutates real GitHub repositories or calls a live AI provider.

[Worker launcher](../../../main_test.go) ·
[Feature suite](../../../test/features) ·
[Development guide](../../development.md) ·
[CircleCI configuration](../../../.circleci/config.yml)

## Immutable scenario configuration

Every Cucumber and benchmark scenario selects a complete, checked-in YAML
profile from `test/.config/` through `Abgleich.use_config`. Keep
`server.yaml` as the default. The Nonnative command Proc passes the selected
path directly to the worker at startup and on restart. Select another profile
for restart scenarios that change settings. Keep worker settings out of
environment overrides in the harness.

[Configuration selection](../../../test/lib/abgleich.rb) ·
[Nonnative command](../../../test/features/support/api.rb) ·
[Default profile](../../../test/.config/server.yaml) ·
[Shared guidance on immutable profiles](../../../bin/skills/testing-standards/references/principles.md)

## Model evaluation

Keep live model evaluation outside automated scenarios. Follow the
[shared guidance on integration and model evaluation](../../../bin/skills/testing-standards/references/principles.md).

[Evaluation guidance](../../development.md)
