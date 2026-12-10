@manual @commands @codereview @review-requests
Feature: Explain how to request reviews when a draft is marked ready
  The worker posts a review guide when an account with write access marks a same-repository draft ready.

  Background:
    Given GitHub App comment commands are configured

  Scenario Outline: Post the review guide for a same-repository draft marked ready by a writer
    Given a contribution from "<source>" by a maintainer
    When GitHub reports "<action>" from "<sender>" with "write" access
    Then the ready notification should return HTTP 204
    And the App should have posted <count> review guides

    Examples:
      | source         | sender          | action           | count |
      | the repository | the author      | ready_for_review | 1     |
      | the repository | the author      | opened           | 0     |
      | the repository | another account | ready_for_review | 1     |
      | the repository | a CI bot        | ready_for_review | 1     |
      | a fork         | the author      | ready_for_review | 0     |

  Scenario: Require repository write access to trigger the guide
    Given a contribution from "the repository" by a maintainer
    When GitHub reports "ready_for_review" from "another account" with "read" access
    Then the ready notification should return HTTP 403
    And the App should have posted 0 review guides

  Scenario: Reject a ready notification when the App installation is suspended
    Given a contribution from "the repository" by a maintainer
    And GitHub reports "suspended installation"
    When GitHub reports "ready_for_review" from "the author" with "write" access
    Then the ready notification should return HTTP 503
    And the App should have posted 0 review guides

  Scenario Outline: Ignore legacy command reminders posted by the App
    Given the App has posted a bare review command on a pull request
    When GitHub delivers the reminder with <count> human review requests in progress
    Then the App should acknowledge the reminder without reacting to it

    Examples:
      | count |
      | 0     |
      | 2     |
