@manual
Feature: Clean up repositories independently
  A repository's unavailable history must not put its branches at risk or stop
  cleanup of another opted-in repository.

  Background:
    Given branch cleanup is configured
    And GitHub has cleanup branches:
      | repository            | branch    | commit age in days | pull request |
      | alexfalkowski/blocked | uncertain | 31                 | none         |
      | alexfalkowski/healthy | abandoned | 31                 | none         |

  Scenario: Clean up a healthy repository when another cannot be inspected
    Given GitHub cannot list branches in repository "alexfalkowski/blocked"
    When the worker runs branch cleanup
    Then cleanup should delete exactly "abandoned"
    And cleanup should preserve exactly "uncertain"
    And the worker should remain healthy

  Scenario: Clean up a healthy repository while an earlier repository stays slow
    Given cleanup runs on a short schedule with a deadline
    And GitHub consistently takes too long to list pull requests in repository "alexfalkowski/blocked"
    When the worker runs branch cleanup
    Then the first "cleanup" sweep should time out in repository "alexfalkowski/blocked"
    And cleanup should delete exactly "abandoned"
    And a later "cleanup" sweep should time out again in repository "alexfalkowski/blocked"
    And cleanup should preserve exactly "uncertain"
    And the worker should remain healthy

  Scenario: Stop before the next repository when throttling follows a branch permission denial
    Given GitHub has cleanup branches:
      | repository            | branch | commit age in days | pull request |
      | alexfalkowski/blocked | denied | 31                 | none         |
    And GitHub rejects the recheck of branch "denied" because "the branch is inaccessible"
    And GitHub throttles the final pull request check for branch "uncertain" in repository "alexfalkowski/blocked"
    When the worker runs branch cleanup
    Then cleanup should report the permission denial at "denied" and throttling at "uncertain"
    And cleanup should leave the branches of repository "alexfalkowski/healthy" unchecked
    And cleanup should make no deletion request

  Scenario: Preserve all branches when repository discovery is incomplete
    Given GitHub cannot finish discovering the cleanup repositories
    When the worker runs branch cleanup
    Then cleanup should preserve exactly "uncertain, abandoned"
    And cleanup should make no deletion request

