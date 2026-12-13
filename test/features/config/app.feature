@manual @reconciliation
Feature: Shared App installation access
  Scheduled automation and maintainer requests use the same authorized App installation.
  Installation tokens renew without restarting the worker.

  Scenario: Automate all repositories available to the installed App
    Given GitHub has repositories with stale auto-merge branches:
      | repository             | branch  | state  |
      | alexfalkowski/infraops | feature | active |
      | alexfalkowski/another  | another | active |
    And the repositories span multiple pages
    When the worker checks auto-merge branches
    Then branch "feature" should be rebased
    And branch "another" in repository "alexfalkowski/another" should be rebased
    And the branch check should succeed
    And GitHub should receive one installation check per sweep and 0 for comment commands

  Scenario: Recheck App access for every maintainer request
    Given GitHub App comment commands are configured
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When GitHub delivers the same automerge comment twice
    Then the comment delivery should return HTTP 204
    And exactly 1 label request should reach GitHub
    And the command comment should show "receipt and acceptance" feedback
    And GitHub should receive one installation check per sweep and 2 for comment commands

  Scenario: Poll with App credentials while comment deliveries are disabled
    Given comment deliveries are disabled
    And GitHub has a stale auto-merge branch "feature"
    When the worker checks auto-merge branches
    Then branch "feature" should be rebased
    And the branch check should succeed

  Scenario: Renew installation tokens between scheduled checks
    Given the installation token approaches expiry after one second
    When the worker checks auto-merge branches
    Then the installation token should be renewed
    And the branch check should succeed

  Scenario: Renew an installation token while processing a check
    Given GitHub has repositories with stale auto-merge branches:
      | repository             | branch  | state  |
      | alexfalkowski/infraops | feature | active |
      | alexfalkowski/infraops | second  | active |
      | alexfalkowski/later    | another | active |
    And installation-token renewal becomes "available" during a check
    When the worker checks auto-merge branches
    Then branch "feature" should be rebased
    And branch "second" should be rebased
    And branch "another" in repository "alexfalkowski/later" should be rebased
    And the installation token should be renewed
    And the branch check should succeed

  Scenario Outline: Defer scheduled checks and signed comments during a token renewal cooldown
    Given GitHub has repositories with stale auto-merge branches:
      | repository             | branch  | state  |
      | alexfalkowski/infraops | feature | active |
      | alexfalkowski/infraops | second  | active |
      | alexfalkowski/later    | another | active |
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And installation-token renewal becomes "<condition>" during a check
    And GitHub App comment commands are configured
    And the first check stops at throttled installation-token renewal with HTTP <status>
    When GitHub becomes available again
    And a maintainer with "write" access comments "/ab status"
    Then the comment delivery should return HTTP 429
    And the comment should make no installation API requests
    And a later scheduled check should defer installation-token renewal during the cooldown
    And the installation cooldown should last 5 seconds
    And branch "feature" should be rebased
    And branch "second" should be rebased
    And branch "another" in repository "alexfalkowski/later" should be rebased
    And the branch check should succeed
    And the installation token should be renewed
    And the worker should log one resumption at or after the cooldown deadline
    And the worker should remain healthy

    Examples:
      | condition                         | status |
      | rate limited                      | 429    |
      | secondarily limited               | 403    |
      | primary quota spent               | 403    |
      | stalled after a retry instruction | 403    |

  Scenario Outline: Pause for a minute when token renewal is throttled without a retry deadline
    Given GitHub has a stale auto-merge branch "feature"
    And installation-token renewal becomes "<condition>" during a check
    When the first check stops at throttled installation-token renewal with HTTP 403
    Then the installation cooldown should last 60 seconds

    Examples:
      | condition                          |
      | secondarily limited without timing |
      | primary quota spent without timing |

  Scenario Outline: Continue reporting ordinary token-renewal failures
    Given GitHub has repositories with stale auto-merge branches:
      | repository             | branch  | state  |
      | alexfalkowski/infraops | feature | active |
      | alexfalkowski/infraops | second  | active |
      | alexfalkowski/later    | another | active |
    And installation-token renewal becomes "<condition>" during a check
    When the worker checks auto-merge branches
    Then the first check should report HTTP <status> renewal failures across pull requests and repositories
    And the worker should remain healthy

    Examples:
      | condition                         | status |
      | unavailable                       | 503    |
      | permission denied                 | 403    |
      | denied with an invalid retry time | 403    |
      | validation refused                | 422    |

  Scenario: Renew installation tokens between comment commands without restarting
    Given GitHub App comment commands are configured
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And an earlier command completed before its installation token approached expiry
    When a maintainer with "write" access comments "/ab automerge"
    Then the comment delivery should return HTTP 204
    And the installation token should be renewed
    And exactly 2 label requests should reach GitHub
    And branch "contribution" should have squash auto-merge enabled

  Scenario Outline: Block automation when installation access fails
    Given GitHub App comment commands are configured
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And GitHub reports "<failure>"
    When a maintainer with "write" access comments "/ab automerge"
    Then the comment delivery should return HTTP 503
    And exactly 0 label requests should reach GitHub
    And the command comment should show "no" feedback
    And the branch check should fail without affecting worker health

    Examples:
      | failure                           |
      | an unavailable installation token |
      | authentication                    |
      | mismatched installation           |
      | mismatched app                    |
      | suspended installation            |
      | empty installation                |
      | missing installation details      |

  Scenario: Reject an installation whose owner changed after a successful sweep
    Given GitHub App comment commands are configured
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the worker has successfully checked the existing repositories
    And the App installation belongs to account "someone"
    When a maintainer with "write" access comments "/ab automerge"
    Then the comment delivery should return HTTP 503
    And exactly 0 label requests should reach GitHub
    And the command comment should show "no" feedback
    And the branch check should fail without affecting worker health

  Scenario: Reject an incomplete installation repository page
    Given GitHub reports "incomplete discovery"
    When the worker checks auto-merge branches
    Then the branch check should fail without affecting worker health
    And no repositories should have been checked
