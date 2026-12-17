@manual @commands
Feature: Explain failed reviews
  Maintainers receive actionable failure feedback without exposing source, provider responses, or credentials.

  @codereview
  Scenario: Identify accepted reviews when the GitHub installation is suspended
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When GitHub suspends the installation while two accepted "review code" requests are pending
    Then the job error should identify both requests and their failed stages
    And neither request should publish a reply or review

  @codereview
  Scenario: Identify a source collection failure before inference
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the review cannot inspect "changed-file list"
    And related source is "missing part of the repository listing"
    When a maintainer with "write" access comments "/ab review code"
    Then code review collection should fail before sharing source
    And the job error should identify the review request at "Source collection"

  @codereview
  Scenario: Explain invalid AI credentials with folded diagnostics
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI provider rejects the review because of "invalid credentials"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review should fail without publishing findings
    And the review failure comment is:
      """markdown
      ### ❌ Abgleich code review

      **Code review failed:** The AI provider rejected its credentials.

      **🛠️ Recovery:** Check the configured AI credentials and restart the worker after replacing them.

      Post a new `/ab review code` request after recovery.

      <details>
      <summary>🔎 Failure details</summary>

      - **📍 Stage:** AI generation
      - [💬 Code review request](#issuecomment-%{request_id})
      - **🔖 Head:** `%{head}`
      - **🔖 Base:** `%{base}`
      - **🧠 Model:** test\-review
      - **📊 Tokens:** Unavailable for this failed attempt.
      - **🔌 Provider:** openai
        - **🔢 Provider turn:** 1
        - **🌐 HTTP status:** 401
        - **🏷️ Provider code:** invalid\_api\_key
        - **🧩 Provider type:** authentication\_error
        - **🆔 Provider request ID:** req\_0123456789abcdef0123456789abcdef

      </details>
      """
    And the job error should identify the review request at "AI generation"
    And the provider failure diagnostics should be:
      | http_status         | 401                  |
      | provider_code       | invalid_api_key      |
      | provider_type       | authentication_error |
      | provider_request_id | known                |
    And provider error contents should remain private
    And exactly 1 request should reach the AI service
    And its failure comment should be posted once

  Scenario Outline: Explain a rejected provider request without exposing its contents
    Given AI <kind> reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI provider rejects the review because of "<problem>"
    When a maintainer with "write" access comments "/ab <command>"
    Then the <kind> review should fail without publishing findings
    And its failure comment should explain "<reason>" with recovery advice
    And its folded failure details should identify the request and revisions
    And the provider failure diagnostics should be:
      | http_status         | <status> |
      | provider_code       | <code>   |
      | provider_type       | <type>   |
      | provider_request_id | known    |
    And provider error contents should remain private
    And exactly <attempts> requests should reach the AI service
    And its failure comment should be posted once

    @codereview
    Examples:
      | kind | command     | problem                  | reason                   | status | code                      | type                  | attempts |
      | code | review code | rate limiting            | rate limited             | 429    | rate_limit_exceeded       | rate_limit_error      | 2        |
      | code | review code | insufficient quota       | quota or spending limit  | 429    | insufficient_quota        | insufficient_quota    | 1        |
      | code | review code | too much source          | context window           | 400    | context_length_exceeded   | invalid_request_error | 1        |
      | code | review code | invalid reasoning state  | encrypted reasoning      | 400    | invalid_encrypted_content | invalid_request_error | 1        |
      | code | review code | denied access            | denied access            | 403    |                           | permission_error      | 1        |
      | code | review code | an unavailable model     | model or endpoint        | 404    | model_not_found           | invalid_request_error | 1        |
      | code | review code | unrecognized diagnostics | rejected the request     | 400    |                           |                       | 1        |

    @secreview
    Examples:
      | kind     | command         | problem                 | reason       | status | code         | type         | attempts |
      | security | review security | an unavailable provider | server error | 503    | server_error | server_error | 2        |

  @codereview
  Scenario Outline: Honor provider instructions that rule out an automatic retry
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI provider rejects the review because of "<problem>"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review should fail without publishing findings
    And its failure comment should explain "<reason>" with recovery advice
    And its failure details should show a provider retry delay of "<delay>"
    And exactly 1 request should reach the AI service
    And its failure comment should be posted once

    Examples:
      | problem                                | reason                        | delay  |
      | a rate limit longer than one minute    | rate limited                  | 1m1s   |
      | a fractional rate limit                | rate limited                  | 1m0.5s |
      | a rate limit specified in milliseconds | rate limited                  | 1m1s   |
      | an explicit retry veto                 | server error                  | 2s     |
      | exhausted quota with a retry delay     | quota or spending limit       | 3s     |
      | a failed response with a retry delay   | incomplete or failed response | 1m1s   |

  @codereview
  Scenario: Stop a scheduled retry when the requested revision changes
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI provider rejects the review because of "rate limiting"
    When a maintainer with "write" access comments "/ab review code"
    And the pull request changes while the code review is waiting to retry
    Then the maintainer should be asked for a code review of the new revision
    And exactly 1 request should reach the AI service
    And no review failure comment should be posted

  @codereview
  Scenario Outline: Explain failures without a provider HTTP error
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI service supplies "<answer>"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review should fail without publishing findings
    And its failure comment should explain "<reason>" with recovery advice
    And its folded failure details should identify the request and revisions
    And the failure should identify provider turn 1
    And exactly 1 request should reach the AI service

    Examples:
      | answer                  | reason                                    |
      | a refusal               | refused the request                       |
      | an unfinished answer    | incomplete or failed response             |
      | no answer               | returned no response                      |
      | an answer arriving late | The AI conversation exceeded its deadline |

  @review-results @secreview
  Scenario: Preserve source-size diagnostics when later inference exceeds context
    Given repository source and public Go dependencies are available for review
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And related source is "a large related file"
    And the AI provider rejects the review after source investigation
    When a maintainer with "write" access comments "/ab review security"
    Then the security review should fail without publishing findings
    And its failure comment should explain "context window" with recovery advice
    And the failure should identify provider turn 4
    And the security generation log should identify "read_sources" as its largest source response
    And exactly 4 requests should reach the AI service

  @codereview
  Scenario: Recover when the provider stalls partway through its first response
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI provider stalls partway through its first review response
    When a maintainer with "write" access comments "/ab review code"
    Then the code review should identify the request and revisions with unavailable token usage
    And the first generation should report an AI HTTP timeout
    And exactly 2 requests should reach the AI service
    And no review failure comment should be posted

  @codereview
  Scenario Outline: Honor a rejection when the provider stalls after sending its headers
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the provider stalls while explaining "<rejection>"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review should fail without publishing findings
    And its failure comment should explain "<reason>" with recovery advice
    And its failure details should show a provider retry delay of "<delay>"
    And exactly 1 request should reach the AI service

    Examples:
      | rejection           | reason                   | delay |
      | a long rate limit   | rate limited             | 1m1s  |
      | invalid credentials | rejected its credentials | 2s    |

  @codereview
  Scenario: Identify the turn that requested an unsupported capability
    Given AI code reviews are configured for this repository
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    And the AI code review answer has "a request outside the approved capabilities"
    When a maintainer with "write" access comments "/ab review code"
    Then the code review should fail without publishing findings
    And its failure comment should explain "unexpected or duplicate tool call" with recovery advice
    And the failure should identify provider turn 1
    And exactly 1 request should reach the AI service
