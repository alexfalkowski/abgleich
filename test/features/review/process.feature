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
    Then the status reply during review is:
      """markdown
      ### 🤖 Abgleich status

      ⏸️ **No automation requested**

      This PR has no `automerge` label and doesn't qualify for automatic Dependabot merging.

      👉 **Next step**

      To request a squash merge, post `/ab automerge` or add the `automerge` label.

      🔀 **GitHub auto-merge** · Disabled

      #### 🔍 Reviews in progress

      | Review | Stage | Elapsed |
      | --- | --- | --- |
      | [Code review](#issuecomment-%{review_id}) | Analysing changes | <elapsed> |

      <details>
      <summary>🔎 Status details</summary>

      - 📋 **Policy** · none
      - 🔖 **Commit** · `%{revision}`
      - 🕒 **Checked** · %{checked_at}
      - 💬 [Status request](#issuecomment-%{request_id})

      This is a snapshot. Running `/ab status` does not trigger automation.

      </details>
      """
    And exactly 1 request should reach the AI service
    And the worker should remain healthy

  @codereview
  Scenario: Show pending reviews for this PR while other PRs occupy the reviewers
    Given AI code reviews are configured for this repository
    And both review commands are enabled
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the aggregate review is waiting behind active reviews
    When the maintainer asks for status while reviews are pending
    Then the status reply during review is:
      """markdown
      ### 🤖 Abgleich status

      ⏸️ **No automation requested**

      This PR has no `automerge` label and doesn't qualify for automatic Dependabot merging.

      👉 **Next step**

      To request a squash merge, post `/ab automerge` or add the `automerge` label.

      🔀 **GitHub auto-merge** · Disabled

      #### 🔍 Reviews in progress

      | Review | Stage | Elapsed |
      | --- | --- | --- |
      | [Code review](#issuecomment-%{review_id}) | Queued | <elapsed> |
      | [Security review](#issuecomment-%{review_id}) | Queued | <elapsed> |

      <details>
      <summary>🔎 Status details</summary>

      - 📋 **Policy** · none
      - 🔖 **Commit** · `%{revision}`
      - 🕒 **Checked** · %{checked_at}
      - 💬 [Status request](#issuecomment-%{request_id})

      This is a snapshot. Running `/ab status` does not trigger automation.

      </details>
      """

  @codereview
  Scenario: Show a review waiting for the provider to accept a retry
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI provider rejects the review because of "rate limiting"
    And a code review has waited at least one second for a retry
    When the maintainer asks for status while reviews are pending
    Then the status reply during review is:
      """markdown
      ### 🤖 Abgleich status

      ⏸️ **No automation requested**

      This PR has no `automerge` label and doesn't qualify for automatic Dependabot merging.

      👉 **Next step**

      To request a squash merge, post `/ab automerge` or add the `automerge` label.

      🔀 **GitHub auto-merge** · Disabled

      #### 🔍 Reviews in progress

      | Review | Stage | Elapsed |
      | --- | --- | --- |
      | [Code review](#issuecomment-%{review_id}) | Waiting to retry | <elapsed> |

      <details>
      <summary>🔎 Status details</summary>

      - 📋 **Policy** · none
      - 🔖 **Commit** · `%{revision}`
      - 🕒 **Checked** · %{checked_at}
      - 💬 [Status request](#issuecomment-%{request_id})

      This is a snapshot. Running `/ab status` does not trigger automation.

      </details>
      """
    And the elapsed review time should include the retry wait

  Scenario Outline: Show a <kind> review collecting source files
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When the maintainer asks for status during <kind> review source collection
    Then the status reply during review is:
      """markdown
      ### 🤖 Abgleich status

      ⏸️ **No automation requested**

      This PR has no `automerge` label and doesn't qualify for automatic Dependabot merging.

      👉 **Next step**

      To request a squash merge, post `/ab automerge` or add the `automerge` label.

      🔀 **GitHub auto-merge** · Disabled

      #### 🔍 Reviews in progress

      | Review | Stage | Elapsed |
      | --- | --- | --- |
      | [<title>](#issuecomment-%{review_id}) | Collecting source files | <elapsed> |

      <details>
      <summary>🔎 Status details</summary>

      - 📋 **Policy** · none
      - 🔖 **Commit** · `%{revision}`
      - 🕒 **Checked** · %{checked_at}
      - 💬 [Status request](#issuecomment-%{request_id})

      This is a snapshot. Running `/ab status` does not trigger automation.

      </details>
      """

    @testreview
    Examples:
      | kind | title       |
      | test | Test review |

    @docreview
    Examples:
      | kind | title                |
      | doc  | Documentation review |

  @secreview
  Scenario: Show a security review during publication
    Given AI security reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When the maintainer asks for status during security review publication
    Then the status reply during review is:
      """markdown
      ### 🤖 Abgleich status

      ⏸️ **No automation requested**

      This PR has no `automerge` label and doesn't qualify for automatic Dependabot merging.

      👉 **Next step**

      To request a squash merge, post `/ab automerge` or add the `automerge` label.

      🔀 **GitHub auto-merge** · Disabled

      #### 🔍 Reviews in progress

      | Review | Stage | Elapsed |
      | --- | --- | --- |
      | [Security review](#issuecomment-%{review_id}) | Publishing review | <elapsed> |

      <details>
      <summary>🔎 Status details</summary>

      - 📋 **Policy** · none
      - 🔖 **Commit** · `%{revision}`
      - 🕒 **Checked** · %{checked_at}
      - 💬 [Status request](#issuecomment-%{request_id})

      This is a snapshot. Running `/ab status` does not trigger automation.

      </details>
      """

  @testreview
  Scenario: Omit a completed review from status
    Given AI test reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the pull request has already received a test review
    When a maintainer with "write" access comments "/ab status"
    Then the status reply is:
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

  @secreview
  Scenario: Accept and complete a review while a repository sweep waits for GitHub
    Given AI security reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And security reviews use infrequent thread maintenance
    And a repository sweep is waiting for GitHub
    When a maintainer with "write" access comments "/ab review security"
    Then the comment delivery should return HTTP 204
    And the command comment should show "receipt and acceptance" feedback
    And a security review should arrive within 2 seconds
    And the review should finish before repository scanning resumes
    And the security review should identify the request and revisions
    And exactly 1 request should reach the AI service
    And the worker should remain healthy

  @codereview
  Scenario: Process a manual request between scheduled maintenance runs
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And code reviews use infrequent thread maintenance
    When a maintainer with "write" access comments "/ab review code"
    Then a code review should arrive within 2 seconds
    And the code review should identify the request and revisions
    And manual code review should leave scheduled maintenance pending
    And exactly 1 request should reach the AI service

  @codereview
  Scenario: Drain requests queued behind active inference
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And four maintainers are waiting for code reviews
    When the AI service completes the active review
    Then all 4 accepted code reviews should finish promptly
    And exactly 4 requests should reach the AI service
    And the worker should remain healthy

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
