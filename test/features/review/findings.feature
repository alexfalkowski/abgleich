@manual @commands @review-results
Feature: Validate and place review findings
  Complete findings appear beside changed lines when possible and remain in the overview when placement is unavailable.

  Scenario Outline: Place findings on both sides of a contribution
    Given AI <kind> reviews are configured for this repository
    And a pull request from "<source>" for branch "contribution" is "waiting for checks"
    And the reviewer reports "findings on added and removed lines"
    When a maintainer with "write" access comments "/ab <command>"
    Then the <kind> review should contain one overview
    And the review should list both blockers before the overview
    And the inline findings should be:
      | path      | line | side  |
      | main.go   | 2    | RIGHT |
      | worker.go | 2    | LEFT  |
    And each inline finding should separate its title, trigger, impact, and suggested fix
    And no successful review should be posted as an ordinary comment

    @codereview
    Examples:
      | kind | command     | source         |
      | code | review code | the repository |

    @secreview
    Examples:
      | kind     | command         | source         |
      | security | review security | the repository |

  Scenario Outline: Preserve findings whose locations cannot be placed
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the contribution renames a reviewed file
    And the reviewer reports "a finding outside the changed lines"
    When a maintainer with "write" access comments "/ab <command>"
    Then the <kind> review should contain one overview
    And the inline findings should be:
      | path       | line | side  |
      | renamed.go | 2    | RIGHT |
      | worker.go  | 2    | LEFT  |
    And the review overview should retain the finding outside the diff at "renamed.go:3 (RIGHT)"

    @codereview
    Examples:
      | kind | command     |
      | code | review code |

    @secreview
    Examples:
      | kind     | command         |
      | security | review security |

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

  Scenario Outline: Reject findings without complete explanations
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the reviewer provides a finding with "<problem>"
    When a maintainer with "write" access comments "/ab <command>"
    Then the <kind> review should fail without publishing findings
    And its failure comment should explain "unreadable or invalid review result" with recovery advice
    And exactly 1 request should reach the AI service
    And no native review should be submitted

    @codereview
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

    @secreview
    Examples:
      | kind     | command         | problem             |
      | security | review security | missing title       |
      | security | review security | missing severity    |
      | security | review security | missing trigger     |
      | security | review security | missing impact      |
      | security | review security | missing fix         |
      | security | review security | blank title         |
      | security | review security | blank trigger       |
      | security | review security | blank impact        |
      | security | review security | blank fix           |
      | security | review security | an invalid severity |

  Scenario Outline: Reject a missing or invalid completion indicator
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI <kind> review answer has "<answer>"
    When a maintainer with "write" access comments "/ab <command>"
    Then the <kind> review should fail without publishing findings
    And its failure comment should explain "unreadable or invalid review result" with recovery advice
    And no native review should be submitted

    @codereview
    Examples:
      | kind | command     | answer             |
      | code | review code | missing completion |
      | code | review code | null completion    |
      | code | review code | invalid completion |

    @secreview
    Examples:
      | kind     | command         | answer             |
      | security | review security | missing completion |
      | security | review security | null completion    |
      | security | review security | invalid completion |
