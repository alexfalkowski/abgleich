@manual @commands @codereview
Feature: Start reviews with all available patches
  Reviewers can request complete files at the reviewed head or base revision.

  @review-results
  Scenario: Check the claimed resolution of a published issue across all review types
    Given AI code reviews are configured for this repository
    And all four review commands are enabled
    And the pull request description ends with "Closes #3448" before attribution
    When a maintainer with "write" access comments "/ab review"
    Then each configured review should identify the request and revisions
    And exactly 4 requests should reach the AI service
    And each reviewer should receive the linked issue for "Closes #3448"

  @review-results
  Scenario: Supply the issue as background for partial work
    Given AI code reviews are configured for this repository
    And the pull request description ends with "Refs #42"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review should identify the request and revisions
    And each reviewer should receive the linked issue for "Refs #42"

  @review-results
  Scenario Outline: Disclose unavailable issue evidence without sharing an unverified response
    Given AI code reviews are configured for this repository
    And the pull request description ends with "Closes #42"
    And GitHub reports "<problem>"
    And the AI code review answer has "no findings"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review decision should be "APPROVED"
    And the code review should disclose external source note "Linked issue: Closes #42"
    And the code reviewer should receive only an unavailable issue notice

    Examples:
      | problem                            |
      | a missing issue                    |
      | a transferred issue                |
      | an issue from another repository   |
      | a different issue URL              |
      | a different issue number           |
      | a pull request instead of an issue |

  @review-results
  Scenario Outline: Ignore unsupported issue references
    Given AI code reviews are configured for this repository
    And the pull request description ends with "<mention>"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review should identify the request and revisions
    And the review should leave linked issues unread

    Examples:
      | mention               |
      | Also see Closes #42   |
      | Refs someone/other#42 |
      | Closes #42 by mistake |
      | #42                   |

  @review-results
  Scenario: Exclude an issue added before GitHub delivers the review request
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When the description changes to "Closes #42" before delivery of the code review request
    Then the code review should identify the request and revisions
    And the review should leave linked issues unread

  @review-results
  Scenario Outline: Continue without the issue when its reference changes in the queue
    Given AI code reviews are configured for this repository
    And the pull request description ends with "<original>"
    And another code review is still being prepared
    And a maintainer's code review request is waiting
    When the pull request description changes to "<updated>"
    Then the queued code review should finish for the original request
    And the review should leave linked issues unread
    And exactly 2 requests should reach the AI service

    Examples:
      | original   | updated    |
      | No issue   | Closes #42 |
      | Closes #42 | No issue   |
      | Closes #42 | Closes #51 |
      | Refs #42   | Closes #42 |

  @review-results
  Scenario: Keep an issue added during retry backoff out of the next attempt
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI provider stalls partway through its first review response
    When a maintainer with "write" access comments "/ab review code"
    And the description changes to "Refs #42" while the code review is waiting to retry
    Then the code review should identify the request and revisions with unavailable token usage
    And exactly 2 requests should reach the AI service
    And the review should leave linked issues unread

  @review-results
  Scenario: Stop before sharing issue text when its reference is removed during lookup
    Given AI code reviews are configured for this repository
    And the pull request description ends with "Closes #42"
    When the issue reference is removed during the code review lookup
    Then the maintainer should be asked to request another code review because the linked issue changed
    And no code review source should be shared
    And no completed code review should be posted

  @review-results
  Scenario: Finish the review when GitHub stalls on the linked issue
    Given AI code reviews are configured for this repository
    And the pull request description ends with "Closes #42"
    And the AI code review answer has "no findings"
    When GitHub leaves the linked issue lookup unanswered during the code review
    Then the code review decision should be "APPROVED"
    And the code review should disclose external source note "Linked issue: Closes #42"
    And the code reviewer should receive only an unavailable issue notice
    And exactly 1 request should reach the AI service

  @review-results
  Scenario: Keep a completed review after an issue is linked
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request has already received a code review
    And the pull request description changes to "Closes #42"
    When a maintainer with "write" access comments "/ab review code"
    Then the original code review should remain without another model call
    And the review should leave linked issues unread

  Scenario Outline: Review every change in a large contribution
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the contribution contains "<changes>"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review should identify the request and revisions
    And the code reviewer should receive "<evidence>"

    Examples:
      | changes                        | evidence                        |
      | more than twenty changed files | the final changed file          |
      | large combined changes         | the end of the combined changes |
      | an oversized individual change | the end of the large change     |

  Scenario: Disclose a missing patch
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the contribution contains "a change without a text diff"
    And the AI code review answer has "no findings"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review decision should be "COMMENTED"
    And the code review should describe no findings within the inspected scope
    And the code reviewer should receive "the missing patch notice"

  @review-results
  Scenario Outline: Approve a complete review of a change with no text hunks
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the contribution contains "<changes>"
    And the AI code review answer has "no findings"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review decision should be "APPROVED"
    And the code reviewer should receive "<evidence>"

    Examples:
      | changes              | evidence                               |
      | an unchanged rename  | the rename without changed lines       |
      | a file mode change   | the modification without changed lines |
      | an added empty file  | the addition without changed lines     |
      | a deleted empty file | the deletion without changed lines     |

  @review-results
  Scenario Outline: Disclose an unverified patch omission
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the contribution contains "<changes>"
    And the AI code review answer has "no findings"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review decision should be "COMMENTED"
    And the code reviewer should receive "the missing patch notice"

    Examples:
      | changes                                   |
      | a patchless change with unknown counts    |
      | an empty addition with missing source     |
      | a binary file replaced with text          |
      | a rename with different contents          |
      | a nonempty addition with zero line counts |
      | a nonempty deletion with zero line counts |

  @review-results
  Scenario: Stop before sharing source when the base tree cannot be retrieved for a rename
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the contribution contains "an unchanged rename"
    And related source is "base tree unavailable"
    When a maintainer with "write" access comments "/ab review code"
    Then code review collection should fail before sharing source

  Scenario: Withhold a review when some changes cannot be read
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And GitHub can retrieve only the first part of the changes
    When a maintainer with "write" access comments "/ab review code"
    Then code review collection should fail before sharing source

  @review-results
  Scenario: Inspect deleted source without revealing unrelated paths at the reviewed base
    Given repository source and public Go dependencies are available for review
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the contribution contains "a deleted source file"
    And the reviewer needs "deleted files"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review decision should be "APPROVED"
    And the reviewer should receive only deleted files from the reviewed base
    And the reviewer should receive the same scope notice for unrelated and nonexistent base paths

  @review-results
  Scenario: Identify an excluded deleted binary at the base revision
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the contribution has a "deleted" binary file
    And the AI code review answer has "no findings"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review decision should be "APPROVED"
    And the deleted binary file should be identified at the reviewed base revision
