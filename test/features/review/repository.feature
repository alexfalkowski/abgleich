@manual @commands @review-results
Feature: Require complete and verified repository source
  Unavailable, inconsistent, or incomplete repository source stops review processing before it can be trusted.

  Background:
    Given repository source and public Go dependencies are available for review
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"

  Scenario Outline: Review a large contribution when GitHub cannot serve all source at once
    Given the contribution changes more than one hundred source files
    And related source is "large requests time out"
    And the AI <kind> review answer has "no findings"
    When a maintainer with "write" access comments "/ab <command>"
    Then the <kind> review decision should be "APPROVED"
    And the <kind> reviewer should receive complete text for every changed file

    @codereview
    Examples:
      | command     | kind |
      | review code | code |

    @secreview
    Examples:
      | command         | kind     |
      | review security | security |

  Scenario Outline: Withhold all source when a later part of a large contribution is unavailable
    Given the contribution changes more than one hundred source files
    And related source is "final changed file unavailable"
    When a maintainer with "write" access comments "/ab <command>"
    Then <kind> review collection should fail before sharing source

    @codereview
    Examples:
      | command     | kind |
      | review code | code |

    @secreview
    Examples:
      | command         | kind     |
      | review security | security |

  @codereview
  Scenario: Diagnose quota exhaustion between source batches without sharing partial results
    Given the contribution changes more than one hundred source files
    And related source is "quota spent on the first batch"
    When a maintainer with "write" access comments "/ab review code"
    Then code review collection should fail before sharing source
    And GitHub should receive only the first batch of source requests
    And its failure comment should explain "The pull request source could not be collected or validated." with recovery advice
    And the code review job should report "a rate limit" for the source failure

  Scenario Outline: Stop before inference when repository source cannot be retrieved completely
    Given related source is "<problem>"
    When a maintainer with "write" access comments "/ab <command>"
    Then <kind> review collection should fail before sharing source

    @codereview
    Examples:
      | command     | kind | problem                                |
      | review code | code | unavailable                            |
      | review code | code | from another revision                  |
      | review code | code | missing part of the repository listing |
      | review code | code | truncated                              |
      | review code | code | missing binary metadata                |
      | review code | code | missing text                           |
      | review code | code | missing byte size                      |
      | review code | code | not a blob                             |
      | review code | code | from another repository                |
      | review code | code | malformed response                     |
      | review code | code | missing repository                     |

    @secreview
    Examples:
      | command         | kind     | problem                     |
      | review security | security | missing truncation metadata |
      | review security | security | incorrect byte size         |
      | review security | security | digest mismatch             |
      | review security | security | missing response data       |

  @codereview
  Scenario Outline: Diagnose a GitHub source query failure in the job log
    Given related source is "<problem>"
    When a maintainer with "write" access comments "/ab review code"
    Then code review collection should fail before sharing source
    And its failure comment should explain "The pull request source could not be collected or validated." with recovery advice
    And the code review job should report "<reason>" for the source failure

    Examples:
      | problem            | reason                 |
      | query errors       | missing or failed data |
      | an exhausted quota | a rate limit           |

  Scenario Outline: Stop investigation instead of publishing with incomplete repository source
    Given the reviewer needs "a batch of related files"
    And related source becomes "<problem>" during investigation
    When a maintainer with "write" access comments "/ab <command>"
    Then the <kind> review should fail without publishing findings
    And exactly 1 request should reach the AI service
    And no unverified helper source should be shared

    @codereview
    Examples:
      | command     | kind | problem              |
      | review code | code | unavailable          |
      | review code | code | missing related file |
      | review code | code | missing text         |

    @secreview
    Examples:
      | command         | kind     | problem                 |
      | review security | security | query errors            |
      | review security | security | from another repository |
      | review security | security | digest mismatch         |

  @codereview
  Scenario: Distinguish missing text from an empty file
    Given the reviewer needs "a related source file"
    And related source is "missing empty file text"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review should fail without publishing findings
    And exactly 1 request should reach the AI service
