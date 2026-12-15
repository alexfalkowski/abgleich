@manual @commands
Feature: Explain canceled or stale reviews
  Maintainers receive authorized feedback when accepted work becomes ineligible or its revisions change.

  Scenario Outline: Explain cancellation of work queued behind another review
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And another <kind> review is still being prepared
    And a maintainer's <kind> review request is waiting
    When the pull request merges before its queued review starts
    Then the <kind> review cancellation should explain "the pull request was merged"
    And the canceled review should not publish findings
    And exactly 1 request should reach the AI service

    @codereview
    Examples:
      | kind     |
      | code     |

    @secreview
    Examples:
      | kind     |
      | security |

  Scenario Outline: Explain cancellation before source submission
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the <kind> review request loses eligibility through "<state>" before review preparation
    When a maintainer with "write" access comments "/ab <command>"
    Then the <kind> review cancellation should explain "<reason>"
    And no <kind> review source should be shared
    And no completed <kind> review should be posted

    @codereview
    Examples:
      | kind | command     | state  | reason                          |
      | code | review code | merged | the pull request was merged     |
      | code | review code | closed | the pull request was closed     |
      | code | review code | draft  | the pull request became a draft |

    @secreview
    Examples:
      | kind     | command         | state  | reason                          |
      | security | review security | merged | the pull request was merged     |
      | security | review security | closed | the pull request was closed     |
      | security | review security | draft  | the pull request became a draft |

  Scenario Outline: Explain cancellation after generation starts
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the <kind> review request loses eligibility through "<state>" during review preparation
    When a maintainer with "write" access comments "/ab <command>"
    Then the <kind> review cancellation should explain "<reason>"
    And no completed <kind> review should be posted
    And exactly 1 request should reach the AI service

    @codereview
    Examples:
      | kind | command     | state  | reason                          |
      | code | review code | merged | the pull request was merged     |
      | code | review code | closed | the pull request was closed     |
      | code | review code | draft  | the pull request became a draft |

    @secreview
    Examples:
      | kind     | command         | state  | reason                          |
      | security | review security | merged | the pull request was merged     |
      | security | review security | closed | the pull request was closed     |
      | security | review security | draft  | the pull request became a draft |

  Scenario Outline: Explain cancellation during source investigation
    Given repository source and public Go dependencies are available for review
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And review authorization changes through "<state>" during investigation
    When a maintainer with "write" access comments "/ab <command>"
    Then the <kind> review cancellation should explain "<reason>"
    And the <kind> review should stop before sharing related source

    @codereview
    Examples:
      | kind | command     | state  | reason                      |
      | code | review code | merged | the pull request was merged |

    @secreview
    Examples:
      | kind     | command         | state  | reason                      |
      | security | review security | closed | the pull request was closed |

  Scenario Outline: Respect withdrawn consent when reporting cancellation
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the <kind> review loses consent through "<change>" before cancellation
    When a maintainer with "write" access comments "/ab <command>"
    Then no <kind> review source should be shared
    And no completed <kind> review should be posted
    And no review cancellation comment should be posted

    @codereview
    Examples:
      | kind | command     | change             |
      | code | review code | permission revoked |
      | code | review code | request edited     |
      | code | review code | request deleted    |

    @secreview
    Examples:
      | kind     | command         | change             |
      | security | review security | permission revoked |
      | security | review security | request edited     |
      | security | review security | request deleted    |

  Scenario Outline: Keep cancellation feedback after GitHub loses its response
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the <kind> review request loses eligibility through "closed" before review preparation
    And GitHub reports an error after publishing the reply
    When a maintainer with "write" access comments "/ab <command>"
    Then the <kind> review cancellation should explain "the pull request was closed"
    And no <kind> review source should be shared
    And no completed <kind> review should be posted

    @codereview
    Examples:
      | kind | command     |
      | code | review code |

    @secreview
    Examples:
      | kind     | command         |
      | security | review security |

  Scenario Outline: Discard a result after either branch changes
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the revision changes through "<change>" while the review is prepared
    When a maintainer with "write" access comments "/ab <command>"
    Then the maintainer should be asked for a <kind> review of the new revision
    And exactly 1 request should reach the AI service

    @codereview
    Examples:
      | kind | command     | change                     |
      | code | review code | a new pull request commit  |
      | code | review code | a new target branch commit |

    @secreview
    Examples:
      | kind     | command         | change                     |
      | security | review security | a new pull request commit  |
      | security | review security | a new target branch commit |
