@manual @commands @codereview @review-requests
Feature: Request every configured review
  Maintainers can use one comment to request every enabled review.
  Each review retains its own consent checks, queue, and revision-specific result.

  Background:
    Given AI code reviews are configured for this repository
    And both review commands are enabled

  Scenario Outline: Request only the selected review when all reviews are enabled
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And all three review commands are enabled
    When a maintainer with "write" access comments "/ab review <kind>"
    Then the command comment should show "receipt and acceptance" feedback
    And the <kind> review should identify the request and revisions
    And no completed <other> review should be posted
    And no completed <remaining> review should be posted
    And exactly 1 request should reach the AI service

    Examples:
      | kind     | other    | remaining |
      | code     | security | test      |
      | security | code     | test      |
      | test     | code     | security  |

  Scenario: Request every configured review on hold without repository opt-in
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the reviewed repository has hold and automatic merging disabled
    When a maintainer with "write" access comments "/ab review"
    Then the command comment should show "receipt and acceptance" feedback
    And the code review should identify the request and revisions
    And the security review should identify the request and revisions
    And exactly 2 requests should reach the AI service

  Scenario: Retry only the failed review from an aggregate request
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI provider is temporarily unavailable for security review
    When a maintainer with "write" access comments "/ab review"
    Then the code review should identify the request and revisions
    And the security review should identify the request and revisions with unavailable token usage
    And each configured review should have exactly one result
    And exactly 3 requests should reach the AI service
    And no review failure comment should be posted

  Scenario: Accept every review within the delivery deadline when GitHub authorization is slow
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And all three review commands are enabled
    When a maintainer requests all reviews while GitHub authorization is slow
    Then the command comment should show "receipt and acceptance" feedback
    And the code review should identify the request and revisions
    And the security review should identify the request and revisions
    And the test review should identify the request and revisions
    And exactly 3 requests should reach the AI service

  Scenario: Accept overlapping review requests for different pull requests
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And all three review commands are enabled
    When maintainers request reviews while status and another review request are in progress
    Then every requested review should be published
    And exactly 9 requests should reach the AI service

  Scenario: Accept only one of two simultaneous aggregate requests for the same PR
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And all three review commands are enabled
    When two maintainers request all reviews at the same time on the contribution
    Then all three reviews should identify the same accepted request
    And exactly 3 requests should reach the AI service

  Scenario: Keep status available when review requests are at capacity
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And all three review commands are enabled
    When two review requests are waiting for GitHub and maintainers submit more commands
    Then every requested review should be published
    And exactly 6 requests should reach the AI service

  Scenario: Reuse an individual review while requesting the remaining reviews
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request has already received a code review
    When a maintainer with "write" access comments "/ab review"
    Then the security review should identify the request and revisions
    And each configured review should have exactly one result
    And exactly 2 requests should reach the AI service

  Scenario: Reuse aggregate results after restart
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And every configured review has already completed
    And the worker has restarted
    When a maintainer with "write" access comments "/ab review"
    Then the command comment should show "receipt and acceptance" feedback
    And each configured review should have exactly one result
    And exactly 2 requests should reach the AI service

  Scenario: Finish verification even when GitHub dismisses a stale approval
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the code review found blockers and the security review completed
    When the maintainer requests all reviews after fixing the blockers and after GitHub dismisses the stale approval
    Then the aggregate should verify the fixes without reopening completed reviews
    And exactly 3 requests should reach the AI service

  Scenario: Reuse completed reviews on a new commit after every blocker was dismissed
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the code review found blockers and the security review completed
    And a follow-up approved the contribution after a maintainer dismissed every code finding
    When the maintainer requests all reviews on a new commit
    Then the command comment should show "receipt and acceptance" feedback
    And native review history should remain unchanged
    And exactly 3 requests should reach the AI service

  Scenario Outline: Complete a fresh aggregate review when code finds blockers first
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And both reviewers approved an earlier revision
    When the maintainer requests all reviews on new changes while the security queue is "<state>"
    Then the new revisions should receive both requested reviews

    Examples:
      | state |
      | busy  |
      | full  |

  Scenario: Decline the whole aggregate on a new commit while a test review is running
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And all three review commands are enabled
    And a test review of the contribution is running
    When a maintainer pushes a commit and requests all reviews followed by a security review
    Then the competing request should identify the busy test review and explain how to retry
    And only the separate security review should be published for the new commit
    And exactly 2 requests should reach the AI service

  Scenario: Retry an aggregate after an individual code audit finds blockers
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And both reviewers approved an earlier revision
    When GitHub redelivers the declined aggregate after the individual code audit finds blockers
    Then the security audit should cover the new revisions without repeating the code audit

  Scenario: Accept a fresh individual audit while the aggregate reuses verification
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the code review found blockers and the security review completed
    And the code review verified the fixes
    When the maintainer requests all reviews and then a fresh code audit on new changes while the code reviewer is busy
    Then the new revisions should receive a full code audit for the individual request

  Scenario: Keep aggregate results reusable by individual commands
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And every configured review has already completed
    When a maintainer with "write" access comments "/ab review code"
    Then the command comment should show "receipt and acceptance" feedback
    And each configured review should have exactly one result
    And exactly 2 requests should reach the AI service

  Scenario: Reuse pending reviews when the aggregate request is delivered twice
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When GitHub delivers the same aggregate review request twice while reviews are running
    Then the code review should identify the request and revisions
    And the security review should identify the request and revisions
    And each configured review should have exactly one result
    And exactly 2 requests should reach the AI service

  Scenario Outline: Decline when no review is configured
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And optional AI commands are disabled with the provider "<provider>"
    When a maintainer with "write" access comments "/ab review"
    Then the command comment should show "receipt and rejection" feedback
    And only merge automation should run in the background
    And the AI service should remain unused

    Examples:
      | provider   |
      | configured |
      | omitted    |

  Scenario: Require current write access for every review
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When a maintainer with "read" access comments "/ab review"
    Then the request should be refused without write access
    And no code review source should be shared
    And no security review source should be shared

  Scenario: Decline fork contributions
    Given a pull request from "a fork" for branch "contribution" is "waiting for checks"
    When a maintainer with "write" access comments "/ab review"
    Then the command comment should show "receipt and rejection" feedback
    And no code review source should be shared
    And no security review source should be shared

  Scenario Outline: Ignore retired and invalid review commands
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And all three review commands are enabled
    When a maintainer with "write" access comments "<command>"
    Then the comment delivery should return HTTP 204
    And the command comment should show "no" feedback
    And the AI service should remain unused

    Examples:
      | command                 |
      | /ab codereview          |
      | /ab secreview           |
      | /ab testreview          |
      | /ab Review              |
      | /ab reviews             |
      | /ab review docs         |
      | /ab review please       |
      | /ab review Security     |
      | /ab review  security    |
      | /ab review security now |

  Scenario Outline: Preserve consent checks before sharing source
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the code review request loses eligibility through "<change>" before review preparation
    When a maintainer with "write" access comments "/ab review"
    Then no code review source should be shared
    And no security review source should be shared

    Examples:
      | change          |
      | request edited  |
      | request deleted |

  Scenario Outline: Recheck aggregate consent before publication
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And permission for the review is withdrawn through "<change>" while the answer is prepared
    When a maintainer with "write" access comments "/ab review"
    Then no completed code review should be posted
    And no completed security review should be posted

    Examples:
      | change               |
      | loss of write access |
      | an edited request    |

  Scenario: Continue requesting other reviews when one queue is full
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the code review queue is full while both reviews are enabled
    When a maintainer with "write" access comments "/ab review"
    Then the request should be temporarily declined
    And the command comment should show "receipt and rejection" feedback
    And the security review should complete after the active reviews finish

  Scenario: Keep cancellation feedback authorized by the aggregate request
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the aggregate review is waiting behind active reviews
    When the pull request merges before its queued review starts
    Then the code review cancellation should explain "merged"
    And the security review cancellation should explain "merged"
    And the canceled review should not publish findings
