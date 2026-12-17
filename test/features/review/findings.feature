@manual @commands @review-results
Feature: Validate and place review findings
  Complete findings appear beside changed lines when possible and remain in the overview when placement is unavailable.

  @secreview
  Scenario: Place findings on both sides of a contribution
    Given AI security reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the reviewer reports "findings on added and removed lines"
    When a maintainer with "write" access comments "/ab review security"
    Then the security review should contain one overview
    And the review should list both blockers before the overview
    And the inline findings should be:
      | path      | line | side  |
      | main.go   | 2    | RIGHT |
      | worker.go | 2    | LEFT  |
    And the inline finding on "main.go" is:
      """markdown
      🐛 **P1 · Preserve successful work**

      🔎 **Trigger:** When work succeeds.

      💥 **Impact:** The updated result loses successful work.

      🛠️ **Suggested fix:** Preserve its successful result.

      Finding `%{finding_id}`
      """
    And the inline finding on "worker.go" is:
      """markdown
      🐛 **P2 · Restore the guard**

      🔎 **Trigger:** When work succeeds.

      💥 **Impact:** The removed guard allowed successful work.

      🛠️ **Suggested fix:** Preserve its successful result.

      Finding `%{finding_id}`
      """
    And the inline findings have distinct IDs
    And no successful review should be posted as an ordinary comment

  @codereview
  Scenario: Preserve findings whose locations cannot be placed
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the contribution renames a reviewed file
    And the reviewer reports "a finding outside the changed lines"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review should contain one overview
    And the inline findings should be:
      | path       | line | side  |
      | renamed.go | 2    | RIGHT |
      | worker.go  | 2    | LEFT  |
    And the review overview should retain the finding outside the diff at "renamed.go:3 (RIGHT)"

  @codereview
  Scenario: Report malformed model output without submitting a review
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the reviewer reports "an unreadable answer"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review should fail without publishing findings
    And its failure comment should explain "unreadable or invalid review result" with recovery advice
    And exactly 1 request should reach the AI service
    And no native review should be submitted

  @codereview
  Scenario Outline: Reject findings without complete explanations
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the reviewer provides a finding with "<problem>"
    When a maintainer with "write" access comments "/ab <command>"
    Then the <kind> review should fail without publishing findings
    And its failure comment should explain "unreadable or invalid review result" with recovery advice
    And exactly 1 request should reach the AI service
    And no native review should be submitted

    Examples:
      | kind | command     | problem             |
      | code | review code | missing title       |
      | code | review code | missing severity    |
      | code | review code | missing trigger     |
      | code | review code | missing impact      |
      | code | review code | missing fix         |
      | code | review code | blank title         |
      | code | review code | blank trigger       |
      | code | review code | blank impact        |
      | code | review code | blank fix           |
      | code | review code | an invalid severity |

  @codereview
  Scenario Outline: Reject a missing or invalid completion indicator
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI <kind> review answer has "<answer>"
    When a maintainer with "write" access comments "/ab <command>"
    Then the <kind> review should fail without publishing findings
    And its failure comment should explain "unreadable or invalid review result" with recovery advice
    And no native review should be submitted

    Examples:
      | kind | command     | answer             |
      | code | review code | missing completion |
      | code | review code | null completion    |
      | code | review code | invalid completion |
