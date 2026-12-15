@manual @commands
Feature: Process accepted reviews independently
  Manual reviews start promptly and leave other commands available.

  @codereview
  Scenario: Decline a second code review while the first is running
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When two maintainers request code review while a review is being prepared
    Then the competing request should identify the busy code review and explain how to retry
    And the code review should identify the request and revisions
    And exactly 1 request should reach the AI service

  @codereview
  Scenario: Publish one review when GitHub delivers a request twice
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When GitHub delivers the same code review request twice
    Then the code review should identify the request and revisions
    And exactly 1 request should reach the AI service

  @codereview
  Scenario: Answer status requests while a review is being prepared
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When the maintainer asks for status while code review is running
    Then exactly 1 request should reach the AI service
    And the worker should remain healthy

  @codereview
  Scenario: Bound pending code review work without blocking automation
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And four maintainers are waiting for code reviews
    When a maintainer with "write" access comments "/ab review code"
    Then the request should be temporarily declined
    And ordinary automation should continue while those code reviews wait

  @codereview
  Scenario: Reissue code review after pending work is lost on restart
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And a code review request was interrupted by restart
    When a maintainer with "write" access comments "/ab review code"
    Then the code review should identify the request and revisions
    And exactly 1 request should reach the AI service

  Scenario Outline: Accept and complete a review while a repository sweep waits for GitHub
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And <kind> reviews use infrequent thread maintenance
    And a repository sweep is waiting for GitHub
    When a maintainer with "write" access comments "/ab <command>"
    Then the comment delivery should return HTTP 204
    And the command comment should show "receipt and acceptance" feedback
    And a <kind> review should arrive within 2 seconds
    And the review should finish before repository scanning resumes
    And the <kind> review should identify the request and revisions
    And exactly 1 request should reach the AI service
    And the worker should remain healthy

    @codereview
    Examples:
      | kind | command     |
      | code | review code |

    @secreview
    Examples:
      | kind     | command         |
      | security | review security |

  Scenario Outline: Process a manual request between scheduled maintenance runs
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And <kind> reviews use infrequent thread maintenance
    When a maintainer with "write" access comments "/ab <command>"
    Then a <kind> review should arrive within 2 seconds
    And the <kind> review should identify the request and revisions
    And manual <kind> review should leave scheduled maintenance pending
    And exactly 1 request should reach the AI service

    @codereview
    Examples:
      | kind | command     |
      | code | review code |

    @secreview
    Examples:
      | kind     | command         |
      | security | review security |

  Scenario Outline: Drain requests queued behind active inference
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And four maintainers are waiting for <kind> reviews
    When the AI service completes the active review
    Then all 4 accepted <kind> reviews should finish promptly
    And exactly 4 requests should reach the AI service
    And the worker should remain healthy

    @codereview
    Examples:
      | kind     |
      | code     |

    @secreview
    Examples:
      | kind     |
      | security |

  @secreview
  Scenario: Decline a second security review while the first is running
    Given AI security reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When two maintainers request security review while a review is being prepared
    Then the competing request should identify the busy security review and explain how to retry
    And the security review should identify the request and revisions
    And exactly 1 request should reach the AI service

  @secreview
  Scenario: Keep branch automation available while a review is being prepared
    Given AI security reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI service is still preparing the security review
    When a maintainer with "write" access comments "/ab status"
    Then the request should be accepted
    And ordinary automation should complete a check while a security review is being prepared
    And the worker should remain healthy

  @secreview
  Scenario: Bound pending security review work without blocking automation
    Given AI security reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And four maintainers are waiting for security reviews
    When a maintainer with "write" access comments "/ab review security"
    Then the request should be temporarily declined
    And ordinary automation should continue while those security reviews wait

  @secreview
  Scenario: Decline another security review while the first request is queued
    Given AI security reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And another security review is still being prepared
    And a maintainer's security review request is waiting
    When another maintainer requests "/ab review security" on the same pull request
    Then the competing request should identify the busy security review and explain how to retry
    And the queued security review should finish for the original request
    And exactly 2 requests should reach the AI service

  @codereview
  Scenario: Give simultaneous retries independent job deadlines
    Given AI code reviews are configured for this repository
    And four maintainers are waiting for code reviews
    And two reviews need to retry while a third occupies the worker
    When the AI service completes the active review
    Then each failed retry should finish in its own code review job run
    And exactly 6 requests should reach the AI service
