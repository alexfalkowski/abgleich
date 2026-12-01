package assessment

import (
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/abgleich/internal/review/internal/history"
)

func (r *reviewReply) assess(result *reviewResult) {
	r.Event = github.ReviewComment
	switch {
	case len(r.Findings)+len(r.InlineFindings) > 0:
		r.Event = github.ReviewRequestChanges
		r.Assessment = "Findings."
		r.Decision = "Request changes."
	case len(r.Unverified) > 0:
		r.Assessment = "Review unfinished."
		r.Decision = "Comment. Approval withheld because earlier blockers remain unverified."
	case !*result.Complete:
		r.Assessment = "Review unfinished."
		r.Decision = "Comment. Approval withheld because the reviewer did not finish. See the overview for remaining work."
	case len(r.Missing) > 0:
		r.Assessment = "Review completed with limitations."
		r.Decision = "Comment. Approval withheld because the worker recorded the limitations below."
	case r.Followup.HasBlockers():
		r.Event = github.ReviewApprove
		r.Assessment = history.FixesVerified
		r.Decision = "Approve. Remaining blockers verified as fixed."
	case r.Followup.IsVerification():
		r.Event = github.ReviewApprove
		r.Assessment = history.BlockersDismissed
		r.Decision = "Approve. All earlier blockers were dismissed."
	case len(r.LowSeverity) > 0:
		r.Event = github.ReviewApprove
		r.Assessment = history.LowSeverityFindings
		r.Decision = "Approve. Only low-severity findings."
	default:
		r.Event = github.ReviewApprove
		r.Assessment = history.NoFindings
		r.Decision = "Approve."
	}
}
