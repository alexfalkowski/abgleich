@commands @manual
Feature: Diagnose an Infraops application release
  A maintainer can request deployment evidence for a merged application release.

  Scenario Outline: Explain the evidence available for historical releases
    Given release diagnosis is configured
    And a "merged" pull request for the "<application>" application with release change scope "one"
    And the deployment evidence is "<evidence>"
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "<outcome>"
    And the release diagnosis includes "<application> <version>"
    And there is exactly 1 release diagnosis reply
    And the worker accepts the release diagnosis request

    Examples:
      | application | version | evidence                               | outcome                 |
      | einblick    | 1.34.0  | failed Pulumi                          | Rollout failed.         |
      | abgleich    | 1.39.0  | failed Pulumi                          | Rollout failed.         |
      | standort    | 3.4.0   | CircleCI error without a Pulumi update | Deployment job errored. |

  Scenario Outline: Select trusted current Pulumi evidence independently of CircleCI
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "<evidence>"
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "<outcome>"

    Examples:
      | evidence                              | outcome                   |
      | active Pulumi                         | Stack update in progress. |
      | successful Pulumi and failed CircleCI | Stack update succeeded.   |
      | spoofed and preview checks            | No stack update observed. |
      | superseded failure                    | Stack update succeeded.   |
      | no deployment evidence                | No stack update observed. |

  Scenario: Reject a CircleCI status for a different merge revision
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "CircleCI status for another commit"
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "Commit status evidence was unavailable."
    And the release diagnosis excludes "Deployment job errored."

  Scenario Outline: Report the Pulumi outcome with its details link when available
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And Pulumi reports a successful update with details URL "<details_url>"
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "<update>"

    Examples:
      | details_url                                                              | update                                                                                                       |
      | https://app.pulumi.com/alexfalkowski/apps/prod/updates/401?source=github | [Pulumi stack update](<https://app.pulumi.com/alexfalkowski/apps/prod/updates/401?source=github>) succeeded. |
      |                                                                          | Pulumi stack update succeeded.                                                                               |

  Scenario Outline: Report available deployment evidence when one lookup fails
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "successful Pulumi and failed CircleCI"
    And GitHub cannot read the "<source>" deployment evidence
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "<outcome>"
    And the release diagnosis includes "<unavailable>"
    And the release diagnosis excludes "Deployment evidence changed during diagnosis."

    Examples:
      | source   | outcome                 | unavailable                             |
      | Pulumi   | Deployment job failed.  | Pulumi check evidence was unavailable.  |
      | CircleCI | Stack update succeeded. | Commit status evidence was unavailable. |

  Scenario Outline: Use only job statuses published by CircleCI
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment job status has "<creator>"
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "No stack update observed."
    And the release diagnosis excludes "`apps_update` job"
    And no deployment telemetry or diagnosis model is contacted

    Examples:
      | creator         |
      | no creator      |
      | another creator |

  Scenario Outline: Reject requests outside the configured release scope
    Given release diagnosis is configured
    And a "<kind>" pull request for the "einblick" application with release change scope "<change>"
    When the maintainer requests release diagnosis
    Then the release diagnosis is rejected
    And no deployment telemetry or diagnosis model is contacted

    Examples:
      | kind             | change |
      | other repository | one    |
      | unmerged         | one    |
      | merged           | none   |

  Scenario: Explain an ambiguous release without contacting external evidence services
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "ambiguous"
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "The release target could not be determined."
    And no deployment telemetry or diagnosis model is contacted

  Scenario: Reuse a published diagnosis after the worker restarts
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "failed Pulumi"
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "Rollout failed."
    Given the worker has restarted
    When GitHub redelivers the release diagnosis request
    Then the worker reuses the published release diagnosis

  Scenario Outline: Publish verified facts once when AI assessment is unavailable
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "failed Pulumi"
    And the diagnosis model returns "<answer>"
    And the release telemetry lookup returns "matching version"
    When the maintainer requests release diagnosis
    And GitHub redelivers the release diagnosis request
    Then the release diagnosis is:
      """markdown
      ### 🤖 Abgleich release diagnosis

      ❌ **Rollout failed.**

      📦 **Release** einblick 1.34.0 ([merge commit](https://github.com/alexfalkowski/infraops/commit/%{merge_sha}))

      - [Pulumi stack update](<https://app.pulumi.com/alexfalkowski/apps/prod/updates/401>) failed.
      - Update started 2026-01-01T00:00:01Z.
      - Einblick reported 2 error records for this version.
      - The cause of the stack update failure remains unconfirmed.

      ⚠️ AI assessment was unavailable.

      👉 **Next step**

      Check the released version's errors in Einblick.

      ↩️ [Release diagnosis request](#issuecomment-%{request_id})
      """
    And there is exactly 1 release diagnosis reply
    And sensitive evidence stays out of model requests, replies, and worker logs

    Examples:
      | answer                       |
      | malformed release assessment |
      | missing release next step    |
      | timeout                      |

  Scenario: Diagnose a configuration failure from the release's error logs
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "failed Pulumi"
    And the release telemetry lookup returns "matching version"
    And the diagnosis model returns "configuration error"
    When the maintainer requests release diagnosis
    Then the release diagnosis is:
      """markdown
      ### 🤖 Abgleich release diagnosis

      ❌ **Rollout failed.**

      📦 **Release** einblick 1.34.0 ([merge commit](https://github.com/alexfalkowski/infraops/commit/%{merge_sha}))

      - [Pulumi stack update](<https://app.pulumi.com/alexfalkowski/apps/prod/updates/401>) failed.
      - Update started 2026-01-01T00:00:01Z.
      - Einblick reported 2 error records for this version.
      - The cause of the stack update failure remains unconfirmed.

      📝 **AI assessment**

      The released service rejected the configuration key queries.concurrency.

      👉 **Next step**

      Compare the deployed configuration with the fields supported by the released version.

      ↩️ [Release diagnosis request](#issuecomment-%{request_id})
      """
    And the Einblick search is scoped to the released application and rollout
    And the diagnosis model receives the version-matched configuration error
    And sensitive evidence stays out of model requests, replies, and worker logs

  Scenario: Report a Pulumi update first seen before publication
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "no deployment evidence"
    And a successful Pulumi update appears during diagnosis
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "Stack update succeeded."
    And the release diagnosis includes "Request a fresh diagnosis for the latest update."
    And the release diagnosis excludes "discarded"
    And no deployment telemetry or diagnosis model is contacted

  Scenario: Discard an assessment when a new Pulumi update replaces the one diagnosed
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "failed Pulumi"
    And a new Pulumi update succeeds while the diagnosis model is answering
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "Stack update succeeded."
    And the release diagnosis includes "Earlier telemetry and the AI assessment were discarded."
    And the release diagnosis excludes "Einblick reported"
    And the release diagnosis excludes "**AI assessment**"
    And there is exactly 1 release diagnosis reply

  Scenario: Withhold an assessment when the final Pulumi lookup fails
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "failed Pulumi"
    And Pulumi checks become unavailable while the diagnosis model is answering
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "Stack update evidence unavailable."
    And the release diagnosis excludes "Deployment evidence changed"
    And the release diagnosis excludes "Einblick reported"
    And the release diagnosis excludes "**AI assessment**"
    And the diagnosis model is contacted once

  Scenario: Recheck permission after inference and before posting the diagnosis
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "failed Pulumi"
    And the maintainer loses write access while the diagnosis model is answering
    When the maintainer requests release diagnosis
    Then the worker discards the release diagnosis
    And the diagnosis model is contacted once

  Scenario: A fresh maintainer comment can diagnose the completed update
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "active Pulumi"
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "Stack update in progress."
    And no deployment telemetry is requested
    And the diagnosis model receives no telemetry counts
    Given the deployment evidence is "successful Pulumi"
    When the maintainer makes a fresh release diagnosis request
    Then the release diagnosis includes "Stack update succeeded."
    And there is exactly 2 release diagnosis reply

  Scenario: Recheck permission before looking up telemetry
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "failed Pulumi"
    And the maintainer loses write access when GitHub reports deployment status
    When the maintainer requests release diagnosis
    Then the worker discards the release diagnosis
    And no deployment telemetry or diagnosis model is contacted

  Scenario: Recheck permission after telemetry and before inference
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "failed Pulumi"
    And the release telemetry lookup returns "permission revoked"
    When the maintainer requests release diagnosis
    Then the worker discards the release diagnosis
    And the Einblick search is scoped to the released application and rollout
    And the diagnosis model is never contacted

  Scenario Outline: Distinguish partial, failed and complete telemetry searches
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "successful Pulumi"
    And the release telemetry lookup returns "<lookup>"
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "<observation>"
    And the release diagnosis includes "Runtime health remains unverified."
    And the Einblick search is scoped to the released application and rollout

    Examples:
      | lookup        | observation                                                                   |
      | partial       | Einblick reported 1 error record for this version within incomplete coverage. |
      | unavailable   | Telemetry was unavailable. log request failed (HTTP 503).                     |
      | older version | Einblick found no error records for this version in the queried window.       |
      | empty page    | Einblick found no error records for this version in the queried window.       |

  Scenario Outline: Publish the Pulumi outcome once when Einblick cannot complete the search
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "failed Pulumi"
    And the release telemetry lookup returns "<lookup>"
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "Rollout failed."
    And the release diagnosis includes "Telemetry was unavailable. <reason>"
    And there is exactly 1 release diagnosis reply
    And the diagnosis model receives no telemetry counts

    Examples:
      | lookup               | reason                        |
      | no content           | log request failed (HTTP 204) |
      | empty body           | invalid log response          |
      | redirect             | log request failed (HTTP 302) |
      | empty continuation   | invalid log response          |
      | stalled continuation | the Einblick lookup timed out |

  Scenario: Count every error while limiting repeated and large log examples across pages
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "failed Pulumi"
    And the release telemetry lookup returns "repeated and large errors"
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "Einblick reported 5 error records for this version."
    And the diagnosis model receives a bounded sample of the five errors
    And the diagnosis model receives the version-matched configuration error

  Scenario: Keep the Pulumi diagnosis when the CircleCI job fails afterwards
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "successful Pulumi and pending CircleCI"
    And the release telemetry lookup returns "matching version"
    And the diagnosis model returns "configuration error"
    And the CircleCI job fails while the diagnosis model is answering
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "Stack update succeeded."
    And the release diagnosis includes "[`apps_update` job](<https://circleci.com/gh/alexfalkowski/infraops/952>)"
    And the release diagnosis includes "The failed job step is unknown."
    And the release diagnosis includes "Einblick reported 2 error records for this version."
    And the release diagnosis includes "The released service rejected the configuration key queries"

  Scenario: Discard results when the merge revision changes before publication
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "failed Pulumi"
    And the merge revision changes while the diagnosis model is answering
    When the maintainer requests release diagnosis
    Then the worker discards the release diagnosis
    And the diagnosis model is contacted once

  Scenario: Follow Einblick's continuation to the released version's error logs
    Given release diagnosis is configured
    And a "merged" pull request for the "einblick" application with release change scope "one"
    And the deployment evidence is "failed Pulumi"
    And the release telemetry lookup returns "five pages"
    And the diagnosis model returns "configuration error"
    When the maintainer requests release diagnosis
    Then the release diagnosis includes "Einblick reported 6 error records for this version."
    And the Einblick search continues with the same filters
    And the worker records one HTTP observation per Einblick request
    And the diagnosis model receives the version-matched configuration error
    And the diagnosis model receives the final error message in full
    And sensitive evidence stays out of model requests, replies, and worker logs
