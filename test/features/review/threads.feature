@manual @commands @review-threads
Feature: Retire outdated review conversations
  Existing App conversations are maintained without another review request or AI inference.

  Scenario Outline: Retire only conversations made outdated by new commits
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request has these existing review conversations:
      | conversation | kind   | state   |
      | stale        | <kind> | current |
      | current      | <kind> | current |
    When new commits make only conversation "stale" outdated
    Then review conversations should be:
      | conversation | resolved |
      | stale        | true     |
      | current      | false    |
    And conversation "stale" should receive exactly 1 resolution request across later checks
    And no AI inference should be requested for conversation maintenance

    @codereview
    Examples:
      | kind     |
      | code     |

    @secreview
    Examples:
      | kind     |
      | security |

    @testreview
    Examples:
      | kind |
      | test |

    @docreview
    Examples:
      | kind |
      | doc  |

  @codereview
  Scenario: Respect conversation ownership and enabled review namespaces
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request has these existing review conversations:
      | conversation       | kind     | state                         |
      | owned              | code     | outdated                      |
      | human-root         | code     | another root author           |
      | other-app-review   | code     | another review author         |
      | ordinary-review    | code     | no result marker              |
      | security-disabled  | security | outdated                      |
      | already-resolved   | code     | resolved                      |
      | permission-missing | code     | cannot resolve                |
    When scheduled review maintenance runs
    Then review conversations should be:
      | conversation       | resolved |
      | owned              | true     |
      | human-root         | false    |
      | other-app-review   | false    |
      | ordinary-review    | false    |
      | security-disabled  | false    |
      | already-resolved   | true     |
      | permission-missing | false    |
    And only conversation "owned" should receive a resolution request
    And no AI inference should be requested for conversation maintenance

  @codereview
  Scenario: Rediscover older conversations after restart
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And 100 current conversations precede an outdated App conversation
    When the worker restarts with those conversations already on GitHub
    Then review conversations should be:
      | conversation | resolved |
      | older-page   | true     |
    And conversation "older-page" should receive exactly 1 resolution request across later checks
    And no AI inference should be requested for conversation maintenance

  @codereview
  Scenario Outline: Respect the refreshed conversation state
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request has these existing review conversations:
      | conversation | kind | state    |
      | changed      | code | outdated |
    And conversation "changed" becomes "<state>" before resolution
    When scheduled review maintenance runs
    Then conversation "changed" should receive no resolution requests
    And no AI inference should be requested for conversation maintenance

    Examples:
      | state          |
      | current        |
      | resolved       |
      | cannot resolve |

  @codereview
  Scenario: Recover a failed resolution while other conversations progress
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request has these existing review conversations:
      | conversation | kind | state    |
      | unavailable  | code | outdated |
      | available    | code | outdated |
    And GitHub cannot resolve conversation "unavailable" while other conversations progress
    When GitHub becomes able to resolve conversations again
    Then review conversations should be:
      | conversation | resolved |
      | unavailable  | true     |
      | available    | true     |
    And no AI inference should be requested for conversation maintenance

  @codereview
  Scenario Outline: Maintain other pull requests when an older listing repeatedly times out
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "older" is "waiting for checks"
    And repository "<repository>" has an open pull request for branch "newer"
    And the pull request for branch "older" has these existing review conversations:
      | conversation | kind | state    |
      | older-stale  | code | outdated |
    And the pull request for branch "newer" has these existing review conversations:
      | conversation   | kind | state               |
      | newer-stale    | code | outdated            |
      | newer-current  | code | current             |
      | newer-foreign  | code | another root author |
      | newer-resolved | code | resolved            |
    And GitHub is persistently slow to list all conversations on branch "older"
    When scheduled review maintenance first runs out of time listing the older conversations
    Then review conversations should be:
      | conversation   | resolved |
      | newer-stale    | true     |
      | older-stale    | false    |
      | newer-current  | false    |
      | newer-foreign  | false    |
      | newer-resolved | true     |
    And the older pull request should get another listing attempt
    And only conversation "newer-stale" should receive a resolution request
    And no AI inference should be requested for conversation maintenance

    Examples:
      | repository               |
      | alexfalkowski/infraops   |
      | alexfalkowski/operations |

  @codereview
  Scenario Outline: Finish both conversation listings after a partial recovery
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "older" is "waiting for checks"
    And repository "<repository>" has an open pull request for branch "newer"
    And the pull request for branch "older" has these existing review conversations:
      | conversation | kind | state    |
      | older-stale  | code | outdated |
    And the pull request for branch "newer" has these existing review conversations:
      | conversation | kind | state    |
      | newer-stale  | code | outdated |
    And either PR's conversations can be listed within a run but both lists exceed the deadline
    And GitHub is persistently slow to list all conversations on branch "older"
    When scheduled review maintenance first runs out of time listing the older conversations
    And GitHub can finish listing the older conversations again
    Then review conversations should be:
      | conversation | resolved |
      | newer-stale  | true     |
      | older-stale  | true     |

    Examples:
      | repository               |
      | alexfalkowski/infraops   |
      | alexfalkowski/operations |

  @codereview
  Scenario: Maintain another repository when the next open pull request closes
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "older" is "waiting for checks"
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And repository "alexfalkowski/operations" has an open pull request for branch "newer"
    And the pull request for branch "older" has these existing review conversations:
      | conversation | kind | state    |
      | older-stale  | code | outdated |
    And the pull request for branch "newer" has these existing review conversations:
      | conversation | kind | state    |
      | newer-stale  | code | outdated |
    And GitHub is persistently slow to list all conversations on branch "older"
    When the contribution closes while maintenance is listing the older conversations
    Then conversation "newer-stale" should be resolved before maintenance retries the older listing

  @codereview
  Scenario: Maintain another repository when listing open pull requests consumes the deadline
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "older" is "waiting for checks"
    And repository "alexfalkowski/operations" has an open pull request for branch "newer"
    And the pull request for branch "older" has these existing review conversations:
      | conversation | kind | state    |
      | older-stale  | code | outdated |
    And the pull request for branch "newer" has these existing review conversations:
      | conversation | kind | state    |
      | newer-stale  | code | outdated |
    And GitHub consistently takes too long to list pull requests in repository "alexfalkowski/infraops"
    When scheduled review maintenance runs
    Then review conversations should be:
      | conversation | resolved |
      | newer-stale  | true     |
      | older-stale  | false    |
    And only conversation "newer-stale" should receive a resolution request

  @codereview
  Scenario: Read remote state after losing a resolution response
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request has these existing review conversations:
      | conversation | kind | state    |
      | unconfirmed  | code | outdated |
    And GitHub loses the response after resolving a conversation
    When scheduled review maintenance runs
    Then review conversations should be:
      | conversation | resolved |
      | unconfirmed  | true     |
    And conversation "unconfirmed" should receive exactly 1 resolution request across later checks
    And no AI inference should be requested for conversation maintenance

  @secreview
  Scenario: Maintain both enabled features on a draft without merge automation
    Given AI security reviews are configured for this repository
    And security reviews and summaries are independently enabled
    And a pull request from "the repository" for branch "contribution" is "a draft"
    And the reviewed repository has hold and automatic merging disabled
    And the pull request has these existing review conversations:
      | conversation | kind     | state    |
      | code         | code     | outdated |
      | security     | security | outdated |
    When scheduled review maintenance runs
    Then review conversations should be:
      | conversation | resolved |
      | code         | true     |
      | security     | true     |
    And no AI inference should be requested for conversation maintenance

  @codereview
  Scenario: Leave conversations on closed pull requests untouched
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "closed"
    And the pull request has these existing review conversations:
      | conversation | kind | state    |
      | closed       | code | outdated |
    When scheduled review maintenance runs
    Then conversation "closed" should receive no resolution requests
    And no AI inference should be requested for conversation maintenance

  Scenario Outline: Ignore review conversations on fork contributions
    Given AI <kind> reviews are configured for this repository
    And a pull request from "a fork" for branch "contribution" is "<condition>"
    And the pull request has these existing review conversations:
      | conversation | kind   | state    |
      | fork         | <kind> | outdated |
    When scheduled review maintenance runs
    Then conversation "fork" should receive no resolution requests
    And review conversations should be:
      | conversation | resolved |
      | fork         | false    |
    And no AI inference should be requested for conversation maintenance

    @codereview
    Examples:
      | kind     | condition          |
      | code     | waiting for checks |
      | code     | a draft            |

    @secreview
    Examples:
      | kind     | condition          |
      | security | waiting for checks |
      | security | a draft            |

  @codereview
  Scenario: Recheck the branch repository before resolving a conversation
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request has these existing review conversations:
      | conversation | kind | state    |
      | moved        | code | outdated |
    And the pull request moves to a fork before conversation resolution
    When scheduled review maintenance runs
    Then conversation "moved" should receive no resolution requests
    And no AI inference should be requested for conversation maintenance
