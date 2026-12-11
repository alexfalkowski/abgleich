@manual @commands
Feature: Discover Abgleich commands from a pull request
  Maintainers can ask for a guide to each command and its consequences.

  Background:
    Given GitHub App comment commands are configured

  Scenario Outline: Publish the guide for a maintainer
    Given a pull request from "<source>" for branch "contribution" is "<state>"
    When a maintainer with "<permission>" access comments "/ab help"
    Then the comment delivery should return HTTP 204
    And the command comment should show "receipt and acceptance" feedback
    And the App should post a help guide listing every command and its safeguards

    Examples:
      | source         | state              | permission |
      | the repository | waiting for checks | write      |
      | a fork         | a draft            | admin      |

  Scenario Outline: Publish help only for an exact command from a writer or administrator
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When a maintainer with "<permission>" access comments "<comment>"
    Then the comment delivery should return HTTP <status>
    And no help guide should be published

    Examples:
      | permission | comment         | status |
      | read       | /ab help        | 403    |
      | write      | /ab help please | 204    |

  Scenario: Decline help if the original comment was edited before delivery
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the help request has already been edited
    When GitHub delivers that comment
    Then the comment delivery should return HTTP 204
    And the command comment should show "receipt and rejection" feedback
    And no help guide should be published
