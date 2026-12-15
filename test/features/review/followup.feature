@manual @commands @codereview @review-results @review-history
Feature: Carry previous blockers into a follow-up review
  Maintainers can verify findings after rewriting a PR and restarting the worker.

  Scenario Outline: Account for previous blockers after a rebase
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request received inline findings that are "<outcome>" after the rebase
    And the worker has restarted
    When the maintainer requests a code review after rebasing and force pushing
    Then the code review decision should be "<decision>"
    And the follow-up should report the previous findings as "<outcome>"

    Examples:
      | outcome    | decision          |
      | still open | CHANGES_REQUESTED |
      | cleared    | APPROVED          |
      | unverified | COMMENTED         |

  Scenario Outline: Exclude inline findings dismissed by a maintainer without a new push
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And an earlier code review found blockers on the contribution
    And a maintainer reacted with thumbs down to the first finding
    And a <reactor> reacted with thumbs down to the second finding
    When the maintainer requests a follow-up without pushing changes
    Then the follow-up should carry forward "<remaining>"
    And the code review decision should be "<decision>"

    Examples:
      | reactor    | decision          | remaining          |
      | reader     | CHANGES_REQUESTED | the second finding |
      | maintainer | APPROVED          | no findings        |

  Scenario Outline: Accept a follow-up while GitHub is slow to check a reader's reaction
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And an earlier code review found blockers on the contribution
    And a reader reacted with thumbs down to the second finding
    When a maintainer requests "<command>" while GitHub delays the reader's permission check
    Then the command comment should show "receipt and acceptance" feedback
    And the original code review should remain without another model call

    Examples:
      | command         |
      | /ab review code |
      | /ab review      |

  Scenario: Retry a follow-up after GitHub cannot read the original inline findings
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And an earlier code review found blockers on the contribution
    And a maintainer reacted with thumbs down to the first finding
    And GitHub could not read the original inline findings when the maintainer requested a follow-up
    When GitHub redelivers the follow-up after the findings become available
    Then the follow-up should carry forward "the second finding"
    And the code review decision should be "CHANGES_REQUESTED"

  Scenario: Give a new blocker its own identity when GitHub redelivers the original review request
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And an earlier code review found blockers on the contribution
    And a maintainer reacted with thumbs down to the first finding
    And a maintainer reacted with thumbs down to the second finding
    When GitHub redelivers the original review request and the reviewer finds a new serious defect
    Then the new defect should request changes with its own finding ID

  Scenario: Verify earlier findings when a base advances and the contribution rebases
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And an earlier code review found blockers on the contribution
    And the worker has restarted
    When the maintainer requests follow-ups as the base advances and the contribution is rebased and fixed
    Then the follow-up should confirm the blockers without opening another thread
    And the reviewer should read the new file at the base while the contribution is behind
    And the reviewer should see the inherited file at the rebased head
    And the fix verification should approve the corrected revision

  Scenario: Verify a head-only fix against the same base before rebasing
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And an earlier code review found blockers on the contribution
    And a follow-up confirmed the blockers using a new file on the base
    When the maintainer requests a review of a fix pushed without rebasing
    Then the reviewer should recheck the file on the unchanged base
    And the fix verification should approve the corrected revision

  Scenario: Verify fixes after the earlier head is gone even when a new P2 is found
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And an earlier code review found blockers on the contribution
    And GitHub has dropped the previously reviewed head tree
    When the reviewer discovers a new "P2" while verifying the fixes
    Then the follow-up should verify the fixes and report the new "P2" as advisory
    And the reviewer should receive current source for the fix

  Scenario Outline: Keep a new serious defect blocking during fix verification
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And an earlier code review found blockers on the contribution
    When the reviewer discovers a new "<severity>" while verifying the fixes
    Then the follow-up should clear the earlier blockers and request changes for the new "<severity>"

    Examples:
      | severity |
      | P0       |
      | P1       |

  Scenario: Leave earlier blockers unverified when current text patches are unavailable
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And an earlier code review found blockers on the contribution
    When the reviewer finds a material defect while GitHub omits the current patches
    Then the review should disclose the missing patches and leave the blockers unverified

  Scenario: Keep the original blockers when retrying a partial verification
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request received inline findings that are "partially verified" after the rebase
    And an earlier follow-up on the rebased contribution reported a new issue and left one previous blocker unverified
    And GitHub redelivered the same request and the reviewer reported a different new issue
    When the maintainer requests another review of the same revisions
    Then the code review decision should be "APPROVED"
    And the follow-up should account for every earlier blocker once

  Scenario: Verify the saved blockers from an incomplete first assessment
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI code review answer has "incomplete with findings"
    And the pull request has already received a code review
    When the maintainer retries the review and finds another material defect
    Then the follow-up should verify the fixes and report the new "P2" as advisory

  Scenario: Stop a follow-up when GitHub cannot verify the earlier review's authorship
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request has already received a code review
    And native review authorship returns "missing results"
    When the maintainer reissues the code review request after new commits
    Then the follow-up should report a source collection failure before sending anything to the model
    And native review history should remain unchanged

  Scenario: Keep blockers active when the latest review has no follow-up record
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request received two requests for changes but only the earlier review saved follow-up context
    When the maintainer reissues the code review request after new commits
    Then the worker should report the missing blocker record without starting a full review
    And native review history should remain unchanged

  Scenario: Keep a partial code review's findings blocking for a security review
    Given AI code reviews are configured for this repository
    And both review commands are enabled
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI code review answer has "incomplete with findings"
    And the pull request has already received a code review
    And the AI security review answer has "no findings"
    When a maintainer with "write" access comments "/ab review security"
    Then the security review decision should be "COMMENTED"
    And its decision should explain that the other review still requests changes

  Scenario: Carry blockers from an older review record that stored fingerprints
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request received blockers in an older review record
    When the maintainer reissues the code review request after new commits
    Then the code review decision should be "APPROVED"
    And the follow-up should clear the original blockers

  Scenario Outline: Preserve an active request for changes when its blocker record is too large
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request received a "<assessment>" review whose blocker record could not fit
    When the maintainer requests another review of the same revisions
    Then the worker should explain that the previous blockers are unavailable
    And native review history should remain unchanged

    Examples:
      | assessment |
      | partial    |
      | completed  |

  Scenario: Reassess newer blockers when the pull request returns to a reviewed revision
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request received inline findings that are "partially verified" after the rebase
    And an earlier follow-up on the rebased contribution reported a new issue and left one previous blocker unverified
    When the maintainer restores the originally reviewed revisions and requests a review
    Then the code review decision should be "APPROVED"
    And the follow-up should account for every earlier blocker once

  Scenario: Keep genuine blockers when a newer lookalike appears in history
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request received inline findings that are "unverified" after the rebase
    And a newer same-feature review belongs to another App
    When the maintainer requests a code review after rebasing and force pushing
    Then the code review decision should be "CHANGES_REQUESTED"
    And the follow-up should report the previous findings as "still open"

  Scenario: Keep genuine blockers when GitHub omits the earlier review author
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request received inline findings that are "unverified" after the rebase
    And GitHub omits the author of the earlier review
    When the maintainer requests a code review after rebasing and force pushing
    Then the code review decision should be "COMMENTED"
    And only the original blocker IDs should reach the model

  Scenario: Keep a redacted finding unresolved
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request received inline findings that are "cleared" after the rebase
    And a maintainer redacted an earlier finding
    When the maintainer requests a code review after rebasing and force pushing
    Then the code review decision should be "COMMENTED"
    And the redacted finding should remain unverified

  Scenario: Stop sending earlier findings after a maintainer redacts one
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request received inline findings that are "cleared" after the rebase
    And the reviewer needs "a related source file"
    When a maintainer redacts an earlier finding while the follow-up runs
    Then the worker should stop the follow-up before sending the finding again
    And the pull request should only have its earlier request for changes

  Scenario: Stop a follow-up when consent is withdrawn while rechecking earlier findings
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And an earlier code review found blockers on the contribution
    And the reviewer needs "a related source file"
    When the requester loses write access while the worker rechecks the saved findings
    Then only the first follow-up request should reach the AI service
    And the pull request should only have its earlier request for changes

  Scenario: Respect a dismissal received during a follow-up
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request received inline findings that are "still open" after the rebase
    When a maintainer dismisses the earlier review while the follow-up runs
    Then the worker should discard the result because the App review history changed
    And the pull request should only have its dismissed review

  Scenario: Respect a partial review that becomes visible during a retry
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And an earlier partial request for changes is temporarily absent from review history
    When the partial review becomes visible while the maintainer's retry runs
    Then the worker should discard the result because the App review history changed
    And the pull request should only have its earlier request for changes

  Scenario: Retry a follow-up after a new dismissal arrives during verification
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And an earlier code review found blockers on the contribution
    And a maintainer reacted with thumbs down to the first finding
    When a maintainer dismisses the remaining finding and requests another code review during verification
    Then the competing request should identify the busy code review and explain how to retry
    And a fresh request after the stale verification finishes should approve the dismissed findings

  Scenario Outline: Withdraw a dismissal while a follow-up is running
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And an earlier code review found blockers on the contribution
    And a second maintainer reacted with thumbs down to the first finding
    And a maintainer reacted with thumbs down to the second finding
    When the second maintainer <change> while the follow-up runs
    Then the worker should discard the result because a finding dismissal changed
    And the pull request should only have its earlier request for changes

    Examples:
      | change                |
      | removes the reaction  |
      | loses write access    |
