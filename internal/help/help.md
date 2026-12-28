### 🤖 Abgleich commands

If you have write or admin access, post a new PR comment containing only the command you want. To retry, post a fresh comment.

| Action | Command | What it does |
| --- | --- | --- |
| ❓ Show help | `/ab help` | Posts this guide. |
| 🔎 Check automation status | `/ab status` | Explains what Abgleich would do on this PR, why, and what to do next. Shows AI reviews in progress on this worker. |
| 🏷️ Request auto-merge | `/ab automerge` | Adds the `automerge` label to request a squash merge when eligible. Start with `/ab status` if you're unsure. |
| 📝 Summarise changes | `/ab summarise` | Posts an AI summary of what changed and where to look. The App posts one summary per PR. |
| 🔍 Request all enabled reviews | `/ab review` | Runs every configured AI review. |
| 🔬 Review code | `/ab review code` | Checks correctness and regressions in the proposed changes. |
| 🛡️ Review security | `/ab review security` | Checks for security issues introduced or worsened by the changes. |
| 🧪 Review tests | `/ab review test` | Checks whether tests cover changed behavior. |
| 📖 Review documentation | `/ab review doc` | Checks whether readers can follow the docs and examples for the changed behavior. |
| 🩺 Diagnose a release | `/ab diagnose release` | Explains deployment evidence for a merged Infraops application release when configured. |

Look for replies and completed reviews in this PR's **Conversation** tab. Summaries and reviews require the corresponding feature and an open, non-draft PR with both branches in this repository. Release diagnosis requires an opted-in Infraops release PR merged to `master`.

> [!WARNING]
> - 🏷️ **Auto-merge can merge this PR.** To withdraw label-based automation, remove `automerge` and disable any active auto-merge in GitHub.
> - ✏️ **Leave command comments unedited.** Editing an AI command can cancel queued or running work.
> - 🔍 Reviews share PR source with the configured AI provider. If the PR description ends with `Closes #N` or `Refs #N` before optional AI attribution, the review also shares the issue title and body from this repository.
> - 🩺 **Release diagnosis shares selected deployment facts with the configured AI provider.** When Einblick is configured, the provider also receives the version-matched error count and messages. The diagnosis is visible to anyone who can read the PR.
