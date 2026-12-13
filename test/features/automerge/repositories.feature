@manual @reconciliation
Feature: Keep opted-in repositories up to date
  The worker discovers the owner's repositories on every sweep.
  Repository failures are isolated and GitHub throttling stops a sweep.

  Scenario: Rebase eligible branches across every repository page
    Given GitHub has repositories with stale auto-merge branches:
      | repository              | state               | branch  |
      | alexfalkowski/infraops  | public              | feature |
      | alexfalkowski/private   | private             | feature |
      | alexfalkowski/archived  | archived            | feature |
      | alexfalkowski/disabled  | disabled            | feature |
      | alexfalkowski/opted-out | auto-merge disabled | feature |
      | someone/foreign         | public              | feature |
    And the repositories span multiple pages
    When the worker checks auto-merge branches
    Then the repositories should have these branch outcomes:
      | repository              | branch  | outcome     |
      | alexfalkowski/infraops  | feature | rebased     |
      | alexfalkowski/private   | feature | rebased     |
      | alexfalkowski/archived  | feature | not rebased |
      | alexfalkowski/disabled  | feature | not rebased |
      | alexfalkowski/opted-out | feature | not rebased |
      | someone/foreign         | feature | not rebased |
    And the branch check should succeed
    And accepted rebases should identify their repositories

  Scenario: Skip pending automation when a repository opts out during a sweep
    Given GitHub event checks are configured between hourly sweeps
    And the Dependabot pull request for branch "dependencies" is "ready to merge"
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And branch "contribution" has the "automerge" label
    And GitHub has a stale auto-merge branch "feature"
    And a scheduled sweep is waiting for its repository snapshot
    When the repository disables "auto-merge" during the sweep
    Then the branch check should succeed
    And no sweep mutations should reach GitHub

  Scenario: Refuse squash actions when the repository disables squash merging during a sweep
    Given GitHub event checks are configured between hourly sweeps
    And the Dependabot pull request for branch "dependencies" is "ready to merge"
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And branch "contribution" has the "automerge" label
    And a scheduled sweep is waiting for its repository snapshot
    When the repository disables "squash merging" during the sweep
    Then the branch check should fail without affecting worker health
    And no sweep mutations should reach GitHub

  Scenario: Discover a repository created after a successful sweep
    Given the worker has successfully checked the existing repositories
    When GitHub adds repository "alexfalkowski/new" with stale auto-merge branch "feature"
    Then branch "feature" in repository "alexfalkowski/new" should be rebased
    And the branch check should succeed

  Scenario: Reconcile an account without repositories
    Given GitHub has no repositories
    When the worker checks auto-merge branches
    Then the branch check should succeed
    And no repositories should have been checked

  Scenario: Reject an installation for another account
    Given GitHub has a stale auto-merge branch "feature"
    And the App installation belongs to account "someone"
    When the worker checks auto-merge branches
    Then the branch check should fail without affecting worker health
    And no repositories should have been checked

  Scenario: Finish discovery before rebasing any repository
    Given GitHub has repositories with stale auto-merge branches:
      | repository           | state  | branch  |
      | alexfalkowski/first  | public | feature |
      | alexfalkowski/second | public | feature |
    And the repositories span multiple pages
    And a later repository page is unavailable
    When the worker checks auto-merge branches
    Then the branch check should fail without affecting worker health
    And no repositories should have been checked

  Scenario: Continue after a repository permission failure
    Given GitHub has repositories with stale auto-merge branches:
      | repository            | state  | branch  |
      | alexfalkowski/blocked | public | feature |
      | alexfalkowski/ready   | public | feature |
    And repository "alexfalkowski/blocked" fails with "permission"
    When the worker checks auto-merge branches
    Then the repositories should have these branch outcomes:
      | repository            | branch  | outcome     |
      | alexfalkowski/blocked | feature | not rebased |
      | alexfalkowski/ready   | feature | rebased     |
    And the branch check should fail without affecting worker health
    And the failure should identify repository "alexfalkowski/blocked"

  Scenario Outline: Isolate repository settings failures
    Given GitHub has repositories with stale auto-merge branches:
      | repository            | state  | branch  |
      | alexfalkowski/blocked | public | feature |
      | alexfalkowski/ready   | public | feature |
    And repository "alexfalkowski/blocked" fails with "<failure>"
    When the worker checks auto-merge branches
    Then the repositories should have these branch outcomes:
      | repository            | branch  | outcome     |
      | alexfalkowski/blocked | feature | not rebased |
      | alexfalkowski/ready   | feature | rebased     |
    And the branch check should fail without affecting worker health
    And the failure should identify repository "alexfalkowski/blocked"

    Examples:
      | failure               |
      | repository settings   |
      | mismatched repository |

  Scenario Outline: Stop a sweep when GitHub reports throttling
    Given GitHub has repositories with stale auto-merge branches:
      | repository              | state  | branch  |
      | alexfalkowski/a-limited | public | feature |
      | alexfalkowski/a-limited | public | sibling |
      | alexfalkowski/z-later   | public | feature |
    And repository "alexfalkowski/z-later" fails with "permission"
    And repository "alexfalkowski/a-limited" fails with "<limit>"
    When the worker checks auto-merge branches
    Then the branch check should fail without affecting worker health
    And the first check should stop at repository "alexfalkowski/a-limited" before repository "alexfalkowski/z-later"
    And the first check should stop before pull request 2 in repository "alexfalkowski/a-limited"

    Examples:
      | limit                                 |
      | rate limit                            |
      | primary rate limit                    |
      | secondary rate limit                  |
      | secondary rate limit without metadata |
      | graphql rate limit                    |
      | graphql secondary limit               |

  Scenario: Stop a sweep when throttling follows a pull request permission denial
    Given GitHub event checks are configured between hourly sweeps
    And GitHub has repositories with stale auto-merge branches:
      | repository            | state  | branch  |
      | alexfalkowski/blocked | public | denied  |
      | alexfalkowski/blocked | public | limited |
      | alexfalkowski/ready   | public | feature |
    And reading pull request 1 in repository "alexfalkowski/blocked" fails with "permission"
    And reading pull request 2 in repository "alexfalkowski/blocked" fails with "rate limit"
    When the worker checks auto-merge branches
    Then the branch check should fail without affecting worker health
    And the check should report a permission denial for pull request 1 and throttling for pull request 2
    And the first check should leave repository "alexfalkowski/ready" unchecked

  Scenario Outline: Deliver a signed comment after GitHub refuses a scheduled rebase
    Given GitHub event checks are configured between hourly sweeps
    And GitHub has a stale auto-merge branch "contribution"
    And GitHub reports "<refusal>"
    When the worker checks auto-merge branches
    Then the branch check should fail
    When a maintainer with "write" access comments "/ab status"
    Then the comment delivery should return HTTP <status>

    Examples:
      | refusal                      | status |
      | GraphQL 403 secondary limit  | 429    |
      | GraphQL 403 permission error | 204    |
      | GraphQL 200 permission error | 204    |

  Scenario Outline: Defer a signed comment after a GraphQL 200 secondary limit
    Given GitHub event checks are configured between hourly sweeps
    And GitHub has a stale auto-merge branch "contribution"
    And GitHub reports "<limit>"
    And secondary throttling has interrupted the scheduled check
    When a maintainer with "write" access comments "/ab status"
    Then the comment delivery should return HTTP 429
    And the comment should make no installation API requests
    And the installation cooldown should last <seconds> seconds

    Examples:
      | limit                                     | seconds |
      | graphql secondary limit                   | 60      |
      | GraphQL secondary limit with retry timing | 30      |

  Scenario: Defer a signed comment after a successful request exhausts the primary quota
    Given GitHub event checks are configured between hourly sweeps
    And the worker has successfully checked the existing repositories
    And GitHub has a stale auto-merge branch "contribution"
    And GitHub reports "exhausted quota after comment feedback"
    When a maintainer with "write" access comments "/ab status"
    Then the comment delivery should return HTTP 204
    When a maintainer with "write" access comments "/ab status"
    Then the comment delivery should return HTTP 429
    And the comment should make no installation API requests

  Scenario: Defer a signed comment when primary quota is exhausted during a secondary-limited sweep
    Given GitHub event checks are configured between hourly sweeps
    And GitHub has a stale auto-merge branch "contribution"
    And a successful comment uses the last of the primary quota while GitHub holds a sweep request
    And secondary throttling has interrupted the scheduled check
    When a maintainer with "write" access comments "/ab status"
    Then the comment delivery should return HTTP 429
    And the comment should make no installation API requests

  Scenario Outline: Defer repository events after a secondary limit without timing
    Given GitHub event checks are configured between hourly sweeps
    And GitHub has repositories with stale auto-merge branches:
      | repository              | state  | branch  |
      | alexfalkowski/a-limited | public | feature |
      | alexfalkowski/z-later   | public | feature |
    And repository "alexfalkowski/a-limited" fails with "<limit>"
    And secondary throttling has interrupted the scheduled check
    When GitHub notifies the worker about repository "alexfalkowski/z-later"
    Then the event should finish without sending installation requests
    And the installation cooldown should last 60 seconds
    And the worker should remain healthy

    Examples:
      | limit                                     |
      | secondary rate limit without metadata     |
      | secondary rate limit without timing (429) |
      | secondary rate limit with exhausted quota |

  Scenario: Defer a repository event when the retry delay has elapsed but the primary quota is still exhausted
    Given GitHub event checks are configured between hourly sweeps
    And GitHub has repositories with stale auto-merge branches:
      | repository              | state  | branch  |
      | alexfalkowski/a-limited | public | feature |
      | alexfalkowski/z-later   | public | feature |
    And GitHub limits repository "alexfalkowski/a-limited" with a retry deadline before the quota reset
    And secondary throttling has interrupted the scheduled check
    And GitHub's retry delay has elapsed while its quota is still exhausted
    When GitHub notifies the worker about repository "alexfalkowski/z-later"
    Then the event should finish without sending installation requests
    And the pause should record GitHub's rate limit evidence and the later deadline

  Scenario: Keep the installation paused until a retry deadline later than the quota reset
    Given GitHub event checks are configured between hourly sweeps
    And GitHub has a stale auto-merge branch "feature"
    And GitHub limits repository "alexfalkowski/infraops" with a retry deadline after the quota reset
    When secondary throttling has interrupted the scheduled check
    Then the pause should record GitHub's rate limit evidence and the later deadline

  Scenario: Resume checking repositories after GitHub's requested delay
    Given GitHub has repositories with stale auto-merge branches:
      | repository              | state  | branch  |
      | alexfalkowski/a-limited | public | feature |
    And repository "alexfalkowski/a-limited" fails with "one secondary rate limit"
    When secondary throttling has interrupted the scheduled check
    Then branch "feature" in repository "alexfalkowski/a-limited" should be rebased
    And the installation cooldown should last 1 second
    And the branch check should succeed
    And the worker should log one resumption at or after the cooldown deadline
    And the worker should remain healthy

  Scenario: Rebase a branch while an earlier repository stays slow
    Given GitHub has repositories with stale auto-merge branches:
      | repository            | state  | branch  |
      | alexfalkowski/blocked | public | feature |
      | alexfalkowski/ready   | public | feature |
    And GitHub consistently takes too long to list pull requests in repository "alexfalkowski/blocked"
    When the worker checks auto-merge branches
    Then the first "auto-merge" sweep should time out in repository "alexfalkowski/blocked"
    And branch "feature" in repository "alexfalkowski/ready" should be rebased
    And a later "auto-merge" sweep should time out again in repository "alexfalkowski/blocked"
    And the worker should remain healthy

  Scenario: Resume checking all repositories after a timeout
    Given GitHub has repositories with stale auto-merge branches:
      | repository            | state  | branch  |
      | alexfalkowski/blocked | public | feature |
      | alexfalkowski/ready   | public | feature |
    And repository "alexfalkowski/blocked" fails with "timeout"
    And a repository timeout has interrupted a sweep
    When repository "alexfalkowski/blocked" recovers
    Then the repositories should have these branch outcomes:
      | repository            | branch  | outcome |
      | alexfalkowski/blocked | feature | rebased |
      | alexfalkowski/ready   | feature | rebased |
    And the branch check should succeed
    And the worker should remain healthy

  Scenario: Give a recovering repository a full sweep to rebase its branch
    Given GitHub has repositories with stale auto-merge branches:
      | repository             | state  | branch  |
      | alexfalkowski/first    | public | earlier |
      | alexfalkowski/second   | public | later   |
    And either repository's pull requests can be listed within a sweep but both lists exceed the deadline
    And GitHub consistently takes too long to list pull requests in repository "alexfalkowski/first"
    And a repository timeout has interrupted a sweep
    When repository "alexfalkowski/first" recovers
    Then branch "later" in repository "alexfalkowski/second" should be rebased
    And branch "earlier" in repository "alexfalkowski/first" should be rebased
    And the worker should remain healthy
