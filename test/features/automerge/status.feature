@manual @commands
Feature: Explain pull request automation with /ab status
  Maintainers can check what Abgleich would do without requesting automation.

  Background:
    Given GitHub App comment commands are configured
    And scheduled pull request listing is unavailable

  Rule: PR eligibility and holds

    Scenario Outline: Explain how a hold affects existing GitHub auto-merge
      Given a pull request from "the repository" for branch "contribution" is "<condition>"
      And branch "contribution" has the "hold" label
      When a maintainer with "write" access comments "  /ab status  "
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ⏸️ **Merge automation is paused**

        The `hold` label pauses Abgleich. GitHub can still merge this PR if auto-merge is enabled.

        👉 **Next step**

        Remove `hold` to resume automation. To stop an existing auto-merge request, disable it in GitHub.

        🔀 **GitHub auto-merge** · <auto-merge>

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · hold
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the command comment should show "receipt and acceptance" feedback
      And the status request should cause no automation mutations

      Examples:
        | condition                       | auto-merge |
        | waiting for checks              | Disabled   |
        | waiting with auto-merge enabled | Enabled    |

    Scenario: Explain how to request automation
      Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
      And branch "contribution" has the "bug" label
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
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
      And the command comment should show "receipt and acceptance" feedback
      And the status request should cause no automation mutations

    Scenario: Explain why a draft is skipped
      Given a pull request from "the repository" for branch "contribution" is "a draft"
      And branch "contribution" has the "automerge" label
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ⏸️ **Draft pull request**

        Abgleich skips merge automation for drafts.

        👉 **Next step**

        Mark this PR ready for review when you want automation to start.

        🔀 **GitHub auto-merge** · Disabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · PR eligibility
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the command comment should show "receipt and acceptance" feedback
      And the status request should cause no automation mutations

    Scenario: Explain why a closed PR is skipped
      Given a pull request from "the repository" for branch "contribution" is "closed"
      And branch "contribution" has the "automerge" label
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ⏸️ **Pull request is closed**

        Abgleich only automates merges for open PRs.

        👉 **Next step**

        No action needed.

        🔀 **GitHub auto-merge** · Disabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · PR eligibility
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the command comment should show "receipt and acceptance" feedback
      And the status request should cause no automation mutations

    Scenario Outline: Explain why merge automation skips forks
      Given a pull request from "a fork" for branch "contribution" is "<condition>"
      And branch "contribution" has the "<label>" label
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ⏸️ **Fork pull request ignored**

        This PR comes from a fork, so it skips the repository's CI. Abgleich requires both branches in the same repository.

        👉 **Next step**

        Open a PR from a branch in the target repository. To cancel existing auto-merge, disable it in GitHub.

        🔀 **GitHub auto-merge** · <auto-merge>

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · PR eligibility
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the command comment should show "receipt and acceptance" feedback
      And the status request should cause no automation mutations

      Examples:
        | condition                      | label     | auto-merge |
        | waiting for checks             | automerge | Disabled   |
        | ready to merge                 | automerge | Disabled   |
        | waiting for checks             | bug       | Disabled   |
        | behind with auto-merge enabled | bug       | Enabled    |

  Rule: Merging and rebasing eligible branches

    Scenario: Explain what happens while merge requirements are pending
      Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
      And branch "contribution" has the "automerge" label
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ▶️ **Abgleich would enable auto-merge**

        GitHub hasn't confirmed this PR is ready. Abgleich would ask GitHub to squash-merge it once all requirements are met.

        👉 **Next step**

        Check GitHub's merge box for outstanding checks, reviews, or other requirements.

        🔀 **GitHub auto-merge** · Disabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · automerge label
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the command comment should show "receipt and acceptance" feedback
      And the status request should cause no automation mutations

    Scenario Outline: Report a labeled PR ready for a squash merge
      Given a pull request from "the repository" for branch "contribution" is "<condition>"
      And branch "contribution" has the "automerge" label
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ✅ **Ready to squash-merge**

        GitHub reports that this PR is ready to merge. Failing optional checks don't block the merge.

        👉 **Next step**

        No action needed. GitHub checks repository rules again when Abgleich attempts the merge.

        🔀 **GitHub auto-merge** · Disabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · automerge label
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the command comment should show "receipt and acceptance" feedback
      And the status request should cause no automation mutations

      Examples:
        | condition               |
        | ready to merge          |
        | failing optional checks |

    Scenario: Explain when Abgleich would request a rebase
      Given a pull request from "the repository" for branch "contribution" is "behind with auto-merge enabled"
      And branch "contribution" has the "bug" label
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        🔄 **Branch needs a rebase**

        This PR is missing commits from the base branch. Abgleich would ask GitHub to rebase it.

        👉 **Next step**

        No new request needed. GitHub may still reject the rebase.

        🔀 **GitHub auto-merge** · Enabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · rebase
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the command comment should show "receipt and acceptance" feedback
      And the status request should cause no automation mutations

    Scenario: Report that the branch includes every base commit
      Given a pull request from "the repository" for branch "contribution" is "waiting with auto-merge enabled"
      And branch "contribution" has the "bug" label
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ✅ **Branch is up to date**

        This PR includes all commits from the base branch.

        👉 **Next step**

        No rebase needed. GitHub manages the existing auto-merge request.

        🔀 **GitHub auto-merge** · Enabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · rebase
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the command comment should show "receipt and acceptance" feedback
      And the status request should cause no automation mutations

  Rule: Repository settings

    Scenario: Explain why the repository needs to allow auto-merge
      Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
      And branch "contribution" has the "automerge" label
      And the repository has auto-merge disabled
      When a maintainer with "admin" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ⏸️ **Repository automation disabled**

        This repository is archived, disabled, or has auto-merge turned off.

        👉 **Next step**

        Ask an administrator to check the repository's status and Allow auto-merge setting.

        🔀 **GitHub auto-merge** · Disabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · repository opt-in
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the status request should cause no automation mutations

    Scenario: Explain why squash merging is required
      Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
      And branch "contribution" has the "automerge" label
      And the repository has squash merging disabled
      When a maintainer with "admin" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ⏸️ **Squash merging unavailable**

        Abgleich requires squash merging, which this repository has disabled.

        👉 **Next step**

        Ask a repository administrator to enable squash merging.

        🔀 **GitHub auto-merge** · Disabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · automerge label
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the status request should cause no automation mutations

    Scenario: Explain why an unlabeled PR cannot opt in to squash merging
      Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
      And the repository has squash merging disabled
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ⏸️ **No automation requested**

        This PR has no `automerge` label and doesn't qualify for automatic Dependabot merging.

        👉 **Next step**

        This repository has disabled squash merging. Ask a repository administrator to enable it.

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
      And the status request should cause no automation mutations

    Scenario: Explain why an excluded Dependabot PR cannot opt in to squash merging
      Given Dependabot automation excludes repositories:
        | repository             |
        | alexfalkowski/infraops |
      And the Dependabot pull request for branch "contribution" is "ready to merge"
      And the repository has squash merging disabled
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ⏸️ **Dependabot automation disabled**

        The worker configuration excludes this repository from automatic Dependabot merging.

        👉 **Next step**

        This repository has disabled squash merging. Ask a repository administrator to enable it.

        🔀 **GitHub auto-merge** · Disabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · Dependabot
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the status request should cause no automation mutations

  Rule: Dependabot exclusions and label consent

    Scenario Outline: Explain how to opt in when Dependabot automation is excluded
      Given Dependabot automation excludes repositories:
        | repository             |
        | alexfalkowski/infraops |
      And the Dependabot pull request for branch "contribution" is "<condition>"
      And branch "contribution" has the "bug" label
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ⏸️ **Dependabot automation disabled**

        The worker configuration excludes this repository from automatic Dependabot merging.

        👉 **Next step**

        To request a squash merge, post `/ab automerge` or add the `automerge` label.

        🔀 **GitHub auto-merge** · Disabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · Dependabot
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the status request should cause no automation mutations

      Examples:
        | condition          |
        | waiting for checks |
        | ready to merge     |

    Scenario: Honor an explicit auto-merge label on an excluded Dependabot PR
      Given Dependabot automation excludes repositories:
        | repository             |
        | alexfalkowski/infraops |
      And the Dependabot pull request for branch "contribution" is "waiting for checks"
      And branch "contribution" has the "automerge" label
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ▶️ **Abgleich would enable auto-merge**

        GitHub hasn't confirmed this PR is ready. Abgleich would ask GitHub to squash-merge it once all requirements are met.

        👉 **Next step**

        Check GitHub's merge box for outstanding checks, reviews, or other requirements.

        🔀 **GitHub auto-merge** · Disabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · automerge label
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the status request should cause no automation mutations

    Scenario: Report a labeled Dependabot PR ready to merge despite the exclusion
      Given Dependabot automation excludes repositories:
        | repository             |
        | alexfalkowski/infraops |
      And the Dependabot pull request for branch "contribution" is "ready to merge"
      And branch "contribution" has the "automerge" label
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ✅ **Ready to squash-merge**

        GitHub reports that this PR is ready to merge. Failing optional checks don't block the merge.

        👉 **Next step**

        No action needed. GitHub checks repository rules again when Abgleich attempts the merge.

        🔀 **GitHub auto-merge** · Disabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · automerge label
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the status request should cause no automation mutations

    Scenario: Report a stale Dependabot branch despite the exclusion
      Given Dependabot automation excludes repositories:
        | repository             |
        | alexfalkowski/infraops |
      And the Dependabot pull request for branch "contribution" is "behind with auto-merge enabled"
      And branch "contribution" has the "bug" label
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        🔄 **Branch needs a rebase**

        This PR is missing commits from the base branch. Abgleich would ask GitHub to rebase it.

        👉 **Next step**

        No new request needed. GitHub may still reject the rebase.

        🔀 **GitHub auto-merge** · Enabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · rebase
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the status request should cause no automation mutations

    Scenario: Report a current Dependabot branch despite the exclusion
      Given Dependabot automation excludes repositories:
        | repository             |
        | alexfalkowski/infraops |
      And the Dependabot pull request for branch "contribution" is "ready with auto-merge enabled"
      And branch "contribution" has the "bug" label
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ✅ **Branch is up to date**

        This PR includes all commits from the base branch.

        👉 **Next step**

        No rebase needed. GitHub manages the existing auto-merge request.

        🔀 **GitHub auto-merge** · Enabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · rebase
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the status request should cause no automation mutations

    Scenario: Explain pending Dependabot automation before label authorization
      Given the Dependabot pull request for branch "contribution" is "waiting for checks"
      And branch "contribution" has the "automerge" label
      And GitHub disabled auto-merge for branch "contribution" "after the maintainer disables it"
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ▶️ **Abgleich would enable auto-merge**

        GitHub hasn't confirmed this PR is ready. Abgleich would ask GitHub to squash-merge it once all requirements are met.

        👉 **Next step**

        Check GitHub's merge box for outstanding checks, reviews, or other requirements.

        🔀 **GitHub auto-merge** · Disabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · Dependabot
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the status request should cause no automation mutations

    Scenario Outline: Explain Dependabot merge readiness before label authorization
      Given the Dependabot pull request for branch "contribution" is "<condition>"
      And branch "contribution" has the "automerge" label
      And GitHub disabled auto-merge for branch "contribution" "after the maintainer disables it"
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ✅ **Ready to squash-merge**

        GitHub reports that this PR is ready to merge. Failing optional checks don't block the merge.

        👉 **Next step**

        No action needed. GitHub checks repository rules again when Abgleich attempts the merge.

        🔀 **GitHub auto-merge** · Disabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · Dependabot
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the status request should cause no automation mutations

      Examples:
        | condition               |
        | ready to merge          |
        | failing optional checks |

  Rule: Label renewal and missing evidence

    Scenario Outline: Explain the need to renew revoked label authorization
      Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
      And branch "contribution" has the "automerge" label
      And GitHub disabled auto-merge for branch "contribution" "<revocation>"
      And the automation events span multiple pages
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ⏸️ **Auto-merge needs to be requested again**

        The `automerge` label is present, but GitHub's history doesn't show a fresh request after the last removal or cancellation.

        👉 **Next step**

        Remove the `automerge` label, wait at least one second, then add it again.

        🔀 **GitHub auto-merge** · Disabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · automerge label
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the status request should cause no automation mutations

      Examples:
        | revocation                                 |
        | after the maintainer disables it           |
        | at the same time as the label is reapplied |

    Scenario: A label without its authorization history needs renewal
      Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
      And branch "contribution" has the "automerge" label
      And GitHub reports "no recorded label authorization"
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ⏸️ **Auto-merge needs to be requested again**

        The `automerge` label is present, but GitHub's history doesn't show a fresh request after the last removal or cancellation.

        👉 **Next step**

        Remove the `automerge` label, wait at least one second, then add it again.

        🔀 **GitHub auto-merge** · Disabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · automerge label
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the status request should cause no automation mutations

    Scenario Outline: Explain when GitHub history cannot confirm label authorization
      Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
      And branch "contribution" has the "automerge" label
      And GitHub reports "<failure>"
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ❓ **Unable to determine automation status**

        GitHub's event history is incomplete, so Abgleich can't verify the `automerge` request.

        👉 **Next step**

        Try `/ab status` again when GitHub's event history is available.

        🔀 **GitHub auto-merge** · Disabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · automerge label
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the status request should cause no automation mutations

      Examples:
        | failure                        |
        | unavailable automation history |
        | incomplete automation history  |

    Scenario Outline: Explain when GitHub cannot compare branches
      Given a pull request from "the repository" for branch "contribution" is "waiting with auto-merge enabled"
      And branch "contribution" has the "bug" label
      And GitHub reports "<failure>"
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 204
      And the status reply is:
        """markdown
        ### 🤖 Abgleich status

        ❓ **Unable to determine automation status**

        GitHub's branch comparison is unavailable, so Abgleich can't tell whether this PR needs a rebase.

        👉 **Next step**

        Try `/ab status` again when GitHub can compare the branches.

        🔀 **GitHub auto-merge** · Enabled

        <details>
        <summary>🔎 Status details</summary>

        - 📋 **Policy** · rebase
        - 🔖 **Commit** · `%{revision}`
        - 🕒 **Checked** · %{checked_at}
        - 💬 [Status request](#issuecomment-%{request_id})

        This is a snapshot. Running `/ab status` does not trigger automation.

        </details>
        """
      And the status request should cause no automation mutations

      Examples:
        | failure            |
        | comparison         |
        | missing comparison |

  Rule: Authorization and publication safeguards

    Scenario Outline: Do not publish status for unauthorized or unrelated commands
      Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
      When a maintainer with "<permission>" access comments "<command>"
      Then the comment delivery should return HTTP <status>
      And no status reply should be published
      And the status request should cause no automation mutations

      Examples:
        | permission | command           | status |
        | read       | /ab status        | 403    |
        | none       | /ab status        | 403    |
        | write      | /ab status please | 204    |
        | write      | /AB status        | 204    |
        | write      | /ab STATUS        | 204    |

    Scenario Outline: Re-read the original status request before publication
      Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
      And its status request is "<condition>"
      When GitHub delivers that comment
      Then the comment delivery should return HTTP <status>
      And no status reply should be published
      And the status request should cause no automation mutations

      Examples:
        | condition           | status |
        | edited              | 204    |
        | now different text  | 204    |
        | now edited          | 204    |
        | for another PR      | 503    |
        | a bot request       | 204    |
        | from another author | 503    |

    Scenario Outline: Refuse to publish a changing status snapshot
      Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
      And branch "contribution" has the "automerge" label
      And its "<field>" changes during status assessment
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 409
      And no status reply should be published
      And the command comment should show "receipt and rejection" feedback
      And the status request should cause no automation mutations

      Examples:
        | field       |
        | head commit |
        | base commit |
        | draft       |
        | state       |
        | readiness   |
        | auto-merge  |
        | labels      |
        | identity    |

    Scenario Outline: Refuse to publish after repository policy changes
      Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
      And its repository "<setting>" setting changes during status assessment
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 409
      And no status reply should be published
      And the command comment should show "receipt and rejection" feedback
      And the status request should cause no automation mutations

      Examples:
        | setting        |
        | auto-merge     |
        | squash merging |

    Scenario Outline: Revalidate authorization before publishing the assessment
      Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
      And its status authorization changes during assessment through "<change>"
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP <status>
      And no status reply should be published
      And the command comment should show "receipt and rejection" feedback
      And the status request should cause no automation mutations

      Examples:
        | change               | status |
        | revoked write access | 403    |
        | an edited comment    | 204    |

    Scenario Outline: Never acknowledge an unconfirmed status publication
      Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
      And GitHub reports "<failure>"
      When a maintainer with "write" access comments "/ab status"
      Then the comment delivery should return HTTP 503
      And exactly 1 status publication attempt should reach GitHub
      And status publication should not be reported as accepted
      And the status request should cause no automation mutations

      Examples:
        | failure                            |
        | an unavailable comment publication |
        | malformed reply                    |
        | incomplete reply                   |
        | missing reply ID                   |
        | wrong reply body                   |
        | mismatched reply                   |
        | lost reply response                |

    Scenario: The command deadline also bounds publishing a status reply
      Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
      And the command has a short processing deadline
      And GitHub reports "reply timeout"
      When a maintainer requests status while publication is slow
      Then the comment delivery should return HTTP 503
      And the command should finish within one second
      And exactly 1 status publication attempt should reach GitHub
      And status publication should not be reported as accepted
      And the status request should cause no automation mutations

    Scenario: Redelivery can publish another revision-specific status reply
      Given a pull request from "the repository" for branch "contribution" is "waiting for checks"
      When GitHub delivers the same status request twice
      Then the comment delivery should return HTTP 204
      And exactly 2 status publication attempts should reach GitHub
      And both status replies are:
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
      And the status request should cause no automation mutations
