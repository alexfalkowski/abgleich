@manual @commands @codereview
Feature: Start reviews with all available patches
  Reviewers can request complete files at the reviewed head or base revision.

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
