@manual @commands @summaries
Feature: Maintainer-requested summaries
  Maintainers can request one advisory explanation of a pull request.
  Requests require current write access and never change pull request automation.

  Background:
    Given AI summaries are configured for this repository

  Scenario: Identify accepted summaries when the GitHub installation is suspended
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When GitHub suspends the installation while two accepted "summarise" requests are pending
    Then the job error should identify both requests and their failed stages
    And neither request should publish a reply or review

  Scenario: Request a summary of a contribution
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When a maintainer with "write" access comments "/ab summarise"
    Then the request should be accepted
    And the summary should identify the request and the pull request revision
    And the operator should see that summary generation succeeded
    And the summary should leave pull request automation unchanged

  Scenario: Request a summary and automerge together
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When a maintainer requests a summary while an automerge request is in progress
    Then the comment delivery should return HTTP 204
    And exactly 1 label request should reach GitHub
    And the summary should identify the request and the pull request revision

  Scenario Outline: Decline fork contributions without generating a summary
    Given a pull request from "a fork" for branch "contribution" is "<condition>"
    When a maintainer with "write" access comments "/ab summarise"
    Then the comment delivery should return HTTP 204
    And the command comment should show "receipt and rejection" feedback
    And no source should be shared with the AI service
    And no completed summary should be posted

    Examples:
      | condition          |
      | waiting for checks |
      | ready to merge     |

  Scenario: Keep an existing summary after new commits and a restart
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request has already been summarised
    And new commits arrived before the worker restarted
    When a maintainer with "write" access comments "/ab summarise"
    Then the original summary should be kept without another AI request

  Scenario: Summarise a new revision while an earlier request is waiting
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When a maintainer requests a summary and asks again after a new commit arrives
    Then the request should be accepted
    And the worker should report the earlier summary request as stale
    And the summary should identify the request and the pull request revision
    And exactly 1 request should reach the AI service

  Scenario: Share one summary between maintainers who ask at the same time
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI service is slow to answer
    When two maintainers request a summary before either receives it
    Then the summary should identify the request and the pull request revision
    And the requests should share one completed summary and one AI call

  Scenario: Keep a posted summary when GitHub reports a publication error
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And GitHub reports an error after publishing the reply
    And the pull request has already been summarised
    And the worker has restarted
    When a maintainer with "write" access comments "/ab summarise"
    Then the original summary should be kept without another AI request

  Scenario: Use a summary that arrives while a maintainer is waiting
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And a maintainer is waiting for a summary
    And an App summary arrives while they wait
    When Abgleich processes the waiting request
    Then the existing summary should satisfy the waiting request

  Scenario: Keep a summary that arrives while the AI service is answering
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And another App summary arrives while the AI service is answering
    When a maintainer with "write" access comments "/ab summarise"
    Then the existing App summary should remain the only summary
    And exactly 1 request should reach the AI service

  Scenario Outline: Decline a new request while four maintainers are already waiting
    Given four maintainers are waiting for their summaries
    And GitHub redelivered one of those summary requests
    And a pull request from "the repository" for branch "another-contribution" is "waiting for checks"
    When a maintainer requests a summary for branch "<branch>"
    Then the request should be temporarily declined
    And ordinary automation should continue while those requests wait

    Examples:
      | branch               |
      | contribution         |
      | another-contribution |

  Scenario Outline: Request a summary regardless of repository topics
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the repository topics are "<topics>"
    When a maintainer with "write" access comments "/ab summarise"
    Then the request should be accepted
    And the summary should identify the request and the pull request revision

    Examples:
      | topics               |
      | none                 |
      | docker, golang, ruby |
      | abgleich-ai          |

  Scenario: Require write access to request a summary
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When a reader requests a summary
    Then the request should be refused without write access
    And no source should be shared with the AI service

  Scenario Outline: Ignore contributions that are not ready for a summary
    Given a pull request from "the repository" for branch "contribution" is "<state>"
    When a maintainer with "write" access comments "/ab summarise"
    Then no source should be shared with the AI service

    Examples:
      | state   |
      | a draft |
      | closed  |

  Scenario: Ignore a request that was edited before delivery
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And its summary request was edited before delivery
    When GitHub delivers that comment
    Then no source should be shared with the AI service

  Scenario Outline: Explain when the AI service cannot supply a usable answer
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI service supplies "<answer>"
    When a maintainer with "write" access comments "/ab summarise"
    Then the maintainer should receive failure feedback without a summary
    And the operator should see that summary generation failed

    Examples:
      | answer                  |
      | a refusal               |
      | an unfinished answer    |
      | no answer               |
      | an answer arriving late |

  Scenario: Request a summary after the AI service recovers
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the operator configures "three retry attempts" for the AI service
    And an earlier request failed while the AI service was busy
    When a maintainer with "write" access comments "/ab summarise"
    Then the summary should identify the request and the pull request revision
    And exactly 2 requests should reach the AI service
    And the worker should remain healthy

  Scenario: Answer a status request while a summary is being prepared
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI service is slow to answer
    When a maintainer requests status while waiting for a summary
    Then the request should be accepted
    And the maintainer should receive this status before the AI service finishes:
      """markdown
      ### 🤖 Abgleich status

      ⏸️ **No automation requested**

      This PR has no `automerge` label and doesn't qualify for automatic Dependabot merging.

      👉 **Next step**

      To request a squash merge, post `/ab automerge` or add the `automerge` label.

      🔀 **GitHub auto-merge** · Disabled

      <details>
      <summary>🔎 Status details</summary>

      - 📋 **Policy** · none
      - 🔖 **Commit** · `%{revision}`
      - 🕒 **Checked** · %{checked_at}
      - 💬 [Status request](#issuecomment-%{request_id})

      This is a snapshot. Running `/ab status` does not trigger automation.

      </details>
      """

  Scenario Outline: Ask for a fresh request when the contribution changes
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the revision changes through "<change>" while the summary is prepared
    When a maintainer with "write" access comments "/ab summarise"
    Then the maintainer should be asked to request a summary of the new revision

    Examples:
      | change                     |
      | a new pull request commit  |
      | a new target branch commit |

  Scenario Outline: Respect withdrawn permission before posting an answer
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And permission for the summary is withdrawn through "<change>" while the answer is prepared
    When a maintainer with "write" access comments "/ab summarise"
    Then no summary should be posted after permission is withdrawn

    Examples:
      | change               |
      | loss of write access |
      | an edited request    |

  Scenario Outline: Continue a summary when repository topics are removed
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the repository topics are "abgleich-ai"
    And repository topics are removed <stage>
    When a maintainer with "write" access comments "/ab summarise"
    Then the summary should identify the request and the pull request revision

    Examples:
      | stage                        |
      | before any source is shared  |
      | while the answer is prepared |

  Scenario: Reissue a request that was interrupted by a restart
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And a summary request was interrupted by a worker restart
    When a maintainer with "write" access comments "/ab summarise"
    Then the summary should identify the request and the pull request revision

  Scenario Outline: Share all changed-file information returned by GitHub
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the contribution contains "<changes>"
    When a maintainer with "write" access comments "/ab summarise"
    Then the summary service should receive "<evidence>"

    Examples:
      | changes                        | evidence                        |
      | more than twenty changed files | the final changed file          |
      | large combined changes         | the end of the combined changes |
      | an oversized individual change | the end of the large change     |
      | a change without a text diff   | the missing patch notice        |

  Scenario: Read the outcome and changes before choosing a file
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the contribution contains "a CI workflow change"
    And the AI service explains the CI workflow change
    When a maintainer with "write" access comments "/ab summarise"
    Then the summary is:
      """markdown
      ### 🤖 Abgleich summary

      CI now runs feature groups separately and combines their coverage before release.


      📝 **What changes**

      - Six feature groups have matching local commands.
      - Coverage profiles stay isolated until aggregation.
      - Deployment waits for both packages and Docker images.



      🔎 **Where to look**

      - [.circleci/config.yml](https://github.com/alexfalkowski/infraops/blob/%{revision}/.circleci/config.yml)\
        follow the test groups through coverage and deployment.
      - [Makefile](https://github.com/alexfalkowski/infraops/blob/%{revision}/Makefile)\
        find the local command for each group.
      - [scripts/coverage\-workspace](https://github.com/alexfalkowski/infraops/blob/%{revision}/scripts/coverage-workspace)\
        see how coverage is kept separate between groups.




      <details>
      <summary>🔎 Summary details</summary>

      **🔖 Commit:** `%{revision}`

      **🧠 Model:** test\-summary

      **🔌 Provider:** openai

      **📊 Tokens:** 100 input (0 cached, 0 cache writes), 40 output including reasoning.

      [💬 Summary request](#issuecomment-%{request_id})

      **🔎 Scope:** PR metadata and changed-file patches returned by GitHub. Complete files were not retrieved; code and tests were not executed.

      </details>
      """

  Scenario Outline: Preserve an answer whose change list cannot be formatted
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI service supplies "<answer>"
    When a maintainer with "write" access comments "/ab summarise"
    Then the unformatted answer should retain "<evidence>"

    Examples:
      | answer               | evidence                        |
      | a longer change list | Restart drops pending requests. |
      | an empty change list | Changes:                        |

  Scenario: Keep reading links when the answer explains a missing patch
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the contribution contains "source changes and an image without a text diff"
    And the AI service explains missing patches after three reading pointers
    When a maintainer with "write" access comments "/ab summarise"
    Then the summary should link the available files before its context note
    And its context note should escape markup and disclose the missing patch

  Scenario: Avoid a reading link to a deleted file
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the contribution contains "a deleted source file"
    And the AI service points the reader to the deleted file
    When a maintainer with "write" access comments "/ab summarise"
    Then the summary should retain the deleted patch without linking the removed file

  Scenario Outline: Ignore comments that only look like an App summary
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And a comment resembling an App summary was posted by "<author>"
    When a maintainer with "write" access comments "/ab summarise"
    Then the summary should identify the request and the pull request revision

    Examples:
      | author      |
      | a human     |
      | another App |

  Scenario: Show model text without activating markup or notifying users
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI service includes markup and mentions in its answer
    When a maintainer with "write" access comments "/ab summarise"
    Then the summary should show the answer without active markup or mentions
    And the summary should preserve complete dollar-bearing links

  Scenario Outline: Respect changes before sharing any source
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the request changes through "<change>" before any source is shared
    When a maintainer with "write" access comments "/ab summarise"
    Then no source should be shared with the AI service
    And no completed summary should be posted

    Examples:
      | change                    |
      | loss of write access      |
      | a new pull request commit |

  Scenario: Allow summaries when automatic merging is disabled
    Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the repository allows summaries but has automatic merging disabled
    When a maintainer with "write" access comments "/ab summarise"
    Then the summary should identify the request and the pull request revision
