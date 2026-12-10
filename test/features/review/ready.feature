@manual @commands @codereview @review-requests
Feature: Post a review command when a draft is marked ready
  The worker posts a review command when a draft author marks a contribution ready.

  Background:
    Given GitHub App comment commands are configured

  Scenario Outline: Post the review command only when the author marks a same-repository draft ready
    Given a contribution from "<source>" by a maintainer
    When GitHub reports "<action>" from "<sender>" with "write" access
    Then the ready notification should return HTTP 204
    And the App should have posted <count> review command comments

    Examples:
      | source         | sender             | action           | count |
      | the repository | the author         | ready_for_review | 1     |
      | the repository | the author         | opened           | 0     |
      | the repository | another maintainer | ready_for_review | 0     |
      | a fork         | the author         | ready_for_review | 0     |

  Scenario: Require the author to have write access
    Given a contribution from "the repository" by a maintainer
    When GitHub reports "ready_for_review" from "the author" with "read" access
    Then the ready notification should return HTTP 403
    And the App should have posted 0 review command comments

  Scenario: Reject a ready notification when the App installation is suspended
    Given a contribution from "the repository" by a maintainer
    And GitHub reports "suspended installation"
    When GitHub reports "ready_for_review" from "the author" with "write" access
    Then the ready notification should return HTTP 503
    And the App should have posted 0 review command comments

  Scenario Outline: Ignore review reminders posted by the App
    Given the App has posted a review reminder on a pull request
    When GitHub delivers the reminder with <count> human review requests in progress
    Then the App should acknowledge the reminder without reacting to it

    Examples:
      | count |
      | 0     |
      | 2     |
