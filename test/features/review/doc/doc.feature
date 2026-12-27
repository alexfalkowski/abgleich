@manual @commands @docreview
Feature: Review documentation from the reader's perspective

  Background:
    Given AI doc reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"

  Scenario: Report a misleading quickstart on the changed README line
    Given all four review commands are enabled
    And the contribution changes only the README quickstart
    When a maintainer with "write" access comments "/ab review doc"
    Then the command comment should show "receipt and acceptance" feedback
    And the doc review should identify the request and revisions
    And the doc review decision should be "CHANGES_REQUESTED"
    And the documentation reviewer should receive the quickstart and read-only source tools
    And the documentation finding should appear on the changed README line
    And source and findings should remain absent from worker logs
    And exactly 1 request should reach the AI service

  Scenario: Check existing guidance when only Go and Ruby code changes
    Given the reviewed project uses "Go and Ruby"
    When a maintainer with "write" access comments "/ab review doc"
    Then the doc review decision should be "APPROVED"
    And the documentation reviewer should receive the changed code and applicable language guides

  Scenario: Request all four independent reviews with one comment
    Given all four review commands are enabled
    When a maintainer with "write" access comments "/ab review"
    Then the code review should identify the request and revisions
    And the security review should identify the request and revisions
    And the test review should identify the request and revisions
    And the doc review should identify the request and revisions
    And exactly 4 requests should reach the AI service
    And each reviewer should receive the PR description and guidance on stated intent

  Scenario: Reuse a documentation review through the aggregate after restart
    Given the pull request has already received a doc review
    And the worker has restarted
    When a maintainer with "write" access comments "/ab review"
    Then the command comment should show "receipt and acceptance" feedback
    And the original doc review should remain without another model call

  Scenario: Verify a documentation fix on a new revision
    Given the pull request has already received a doc review
    And the reviewed contribution has new commits
    And the AI doc review answer has "no findings"
    When a maintainer with "write" access comments "/ab review doc"
    Then the doc review decision should be "APPROVED"
    And the doc review assessment should be "Fixes verified"

  Scenario: Preserve documentation blockers when the reviewer is disabled
    Given the pull request has already received a doc review
    And the worker restarts with only code reviews enabled
    And the AI code review answer has "no findings"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review decision should be "COMMENTED"
    And its decision should explain that the other review still requests changes

  Scenario: Refuse to share source without write access
    When a maintainer with "read" access comments "/ab review doc"
    Then the request should be refused without write access
    And no doc review source should be shared

  Scenario: Recheck consent before sharing source
    Given the doc review request loses eligibility through "request edited" before review preparation
    When a maintainer with "write" access comments "/ab review doc"
    Then no doc review source should be shared
    And no completed doc review should be posted

  Scenario: Discard the review if the head changes during inference
    Given the doc review request loses eligibility through "head changed" during review preparation
    When a maintainer with "write" access comments "/ab review doc"
    Then no completed doc review should be posted
    And exactly 1 request should reach the AI service
