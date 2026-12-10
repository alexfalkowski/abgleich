### 🤖 Request an Abgleich review

If you have write or admin access, post a new PR comment containing only the command for the review you want.

| Review | Command | What it checks |
| --- | --- | --- |
| 🔍 All enabled reviews | `/ab review` | Runs every configured review. |
| 🔬 Code | `/ab codereview` | Correctness and regressions in the proposed changes. |
| 🛡️ Security | `/ab secreview` | Security issues introduced or worsened by the changes. |
| 🧪 Test quality | `/ab testreview` | Whether tests cover changed behavior. |

Open the completed review in this PR's **Conversation** tab. Inline findings link to the changed lines.
