@manual @commands @secreview
Feature: Choose whether maintainers can request security reviews
  Security reviews are separately enabled and require a configured model and provider.

  Scenario Outline: Refuse invalid security review configuration
    Given AI security reviews are configured for this repository
    And the security review configuration has "<problem>"
    When the operator starts the worker
    Then the worker should refuse to start

    Examples:
      | problem             |
      | no AI provider      |
      | no model            |
      | an empty model      |
      | an invalid interval |
      | an invalid timeout  |
      | an invalid effort   |

  Scenario: Leave disabled security review commands unused
    Given AI security reviews are configured for this repository
    And the security review configuration has "disabled reviews"
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When a maintainer with "write" access comments "/ab review security"
    Then the command comment should show "receipt and rejection" feedback
    And the AI service should remain unused

  Scenario: Request a security review with the default schedule
    Given AI security reviews are configured for this repository
    And the security review configuration has "the default schedule"
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When a maintainer with "write" access comments "/ab review security"
    Then a security review should arrive within 40 seconds
    And the security review should identify the request and revisions

  Scenario: Keep code reviews available when security settings are omitted
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When a maintainer with "write" access comments "/ab review security"
    Then the command comment should show "receipt and rejection" feedback
    And the AI service should remain unused
    When a maintainer with "write" access comments "/ab review"
    Then the command comment should show "receipt and acceptance" feedback
    And the code review should identify the request and revisions
    And exactly 1 request should reach the AI service
