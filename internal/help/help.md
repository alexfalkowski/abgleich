### 🤖 Abgleich commands

If you have write or admin access, post a new PR comment containing only the command you want. To retry, post a fresh comment.

| Action | Command | What it does |
| --- | --- | --- |
| ❓ Show help | `/ab help` | Posts this guide. |
| 🔎 Check automation status | `/ab status` | Explains what Abgleich would do on this PR, why, and what to do next. |
| 🏷️ Request auto-merge | `/ab automerge` | Adds the `automerge` label to request a squash merge when eligible. Start with `/ab status` if you're unsure. |
| 📝 Summarise changes | `/ab summarise` | Posts an AI summary of what changed and where to look. The App posts one summary per PR. |
| 🔍 Request all enabled reviews | `/ab review` | Runs every configured AI review. |
| 🔬 Review code | `/ab review code` | Checks correctness and regressions in the proposed changes. |
| 🛡️ Review security | `/ab review security` | Checks for security issues introduced or worsened by the changes. |
| 🧪 Review tests | `/ab review test` | Checks whether tests cover changed behavior. |

Look for replies and completed reviews in this PR's **Conversation** tab. AI commands require the corresponding feature to be enabled and an open, non-draft PR with both branches in this repository.

> [!WARNING]
> - 🏷️ **Auto-merge can merge this PR.** To withdraw label-based automation, remove `automerge` and disable any active auto-merge in GitHub.
> - ✏️ **Leave command comments unedited.** Editing a summary or review request can cancel queued or running work.
