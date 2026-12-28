### 🤖 Request an Abgleich review

If you have write or admin access, post a new PR comment containing only the command for the review you want.

| Review | Command | What it checks |
| --- | --- | --- |
| 🔍 All enabled reviews | `/ab review` | Runs every configured review. |
| 🔬 Code | `/ab review code` | Correctness and regressions in the proposed changes. |
| 🛡️ Security | `/ab review security` | Security issues introduced or worsened by the changes. |
| 🧪 Test quality | `/ab review test` | Whether tests cover changed behavior. |
| 📖 Documentation | `/ab review doc` | Whether the docs and examples help readers use what changed. |

Open the completed review in this PR's **Conversation** tab. Inline findings link to the changed lines.

> [!WARNING]
> Reviews share PR source with the configured AI provider. If the PR description ends with `Closes #N` or `Refs #N` before optional AI attribution, the review also shares the issue title and body from this repository.
>
> Leave your review command comment unedited. Editing it cancels queued or running reviews, even if the command text stays the same. To retry, post a new comment with the same command.
