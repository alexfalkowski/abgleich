package automerge

import (
	"github.com/alexfalkowski/abgleich/internal/automerge/internal/strategy"
	"github.com/alexfalkowski/abgleich/internal/github"
	"github.com/alexfalkowski/go-service/v4/context"
)

// DecisionUnavailable identifies assessments that lack the evidence needed for a policy decision.
const DecisionUnavailable = "Unable to determine automation status"

// DecisionReadyToMerge means GitHub reported the PR ready for a squash merge.
const DecisionReadyToMerge = "Ready to squash-merge"

// DecisionBranchCurrent means the PR branch includes all commits from the base branch.
const DecisionBranchCurrent = "Branch is up to date"

// DecisionBranchBehind means the PR branch is missing commits from the base branch.
const DecisionBranchBehind = "Branch needs a rebase"

// Action aliases [strategy.Action] for read-only automation assessments.
type Action = strategy.Action

// Assessment explains an observed automation decision and its evidence limits.
// Action describes a possible request, not a promise that reconciliation or
// GitHub will perform it. Creating an assessment never requests automation.
type Assessment struct {
	// Policy names the first applicable automation policy or eligibility gate.
	Policy string

	// Decision summarizes the observed outcome for a maintainer.
	Decision string

	// Reason explains the evidence or missing information behind the decision.
	Reason string

	// NextStep suggests how a maintainer can proceed from the observed state.
	NextStep string

	// Action identifies a possible merge, enable, or rebase request; empty means no action is indicated.
	Action Action
}

// Assess explains the first applicable policy for the supplied repository and
// PR snapshots without requesting automation. It may read complete history or
// branch comparisons. Remote evidence failures produce an unavailable assessment;
// callers must observe cancellation and recheck changing snapshots before use.
func (r *Reconciler) Assess(ctx context.Context, repo *github.Repository, pull *github.PullRequest) Assessment {
	if !strategy.EligibleRepository(repo) {
		return Assessment{
			Policy: "repository opt-in", Decision: "Repository automation disabled",
			Reason:   "This repository is archived, disabled, or has auto-merge turned off.",
			NextStep: "Ask an administrator to check the repository's status and Allow auto-merge setting.",
		}
	}

	if !strategy.Eligible(pull) {
		return explainIneligible(pull)
	}

	if err := github.ValidatePullRequestMetadata(pull); err != nil {
		return Assessment{
			Policy: "pull request metadata", Decision: DecisionUnavailable,
			Reason:   "GitHub returned incomplete branch information for this PR.",
			NextStep: "Try `/ab status` again when GitHub can provide the missing information.",
		}
	}

	if !r.github.IsSameRepository(repo, pull) {
		return Assessment{
			Policy: "PR eligibility", Decision: "Fork pull request ignored",
			Reason:   "This PR comes from a fork, so it skips the repository's CI. Abgleich requires both branches in the same repository.",
			NextStep: "Open a PR from a branch in the target repository. To cancel existing auto-merge, disable it in GitHub.",
		}
	}

	if selected := r.matchingStrategy(repo, pull); selected != nil {
		// Decision reasons retain unavailable evidence alongside remote errors.
		decision, _ := selected.Assess(ctx, repo, pull)
		return explainDecision(repo, decision)
	}

	return Assessment{
		Policy: "none", Decision: "No automation requested",
		Reason:   "This PR has no `automerge` label and doesn't qualify for automatic Dependabot merging.",
		NextStep: mergeRequestNextStep(repo),
	}
}

// SamePolicyState compares revision, repository settings, and PR eligibility
// and merge state across snapshots. It does not establish atomicity of history
// or comparison reads, nor validate command authorization.
func (r *Reconciler) SamePolicyState(currentRepo, expectedRepo *github.Repository, current, expected *github.PullRequest) bool {
	samePullRequest := r.github.IsSamePullRequest(current, expected)
	sameBaseCommit := current.GetBase().GetSHA() == expected.GetBase().GetSHA()
	sameUpdatedAt := current.GetUpdatedAt().Equal(expected.GetUpdatedAt())
	sameRevision := samePullRequest && sameBaseCommit && sameUpdatedAt
	sameSettings := sameRepositorySettings(currentRepo, expectedRepo)
	sameEligibility := sameStatusEligibility(current, expected)
	sameMergeState := sameStatusMergeState(current, expected)

	return sameSettings && sameEligibility && sameMergeState && sameRevision
}

func mergeRequestNextStep(repo *github.Repository) string {
	if !repo.GetAllowSquashMerge() {
		return "This repository has disabled squash merging. Ask a repository administrator to enable it."
	}

	return "To request a squash merge, post `/ab automerge` or add the `automerge` label."
}

func explainDecision(repo *github.Repository, decision strategy.Decision) Assessment {
	assessment := Assessment{Policy: decision.Policy, Action: decision.Action}

	switch decision.Reason {
	case strategy.ReasonDependabotExcluded:
		assessment.Decision = "Dependabot automation disabled"
		assessment.Reason = "The worker configuration excludes this repository from automatic Dependabot merging."
		assessment.NextStep = mergeRequestNextStep(repo)
	case strategy.ReasonReadyToMerge:
		assessment.Decision = DecisionReadyToMerge
		assessment.Reason = "GitHub reports that this PR is ready to merge. Failing optional checks don't block the merge."
		assessment.NextStep = "No action needed. GitHub checks repository rules again when Abgleich attempts the merge."
	case strategy.ReasonPendingRequirements:
		assessment.Decision = "Abgleich would enable auto-merge"
		assessment.Reason = "GitHub hasn't confirmed this PR is ready. Abgleich would ask GitHub to squash-merge it once all requirements are met."
		assessment.NextStep = "Check GitHub's merge box for outstanding checks, reviews, or other requirements."
	case strategy.ReasonSquashMergeDisabled:
		assessment.Decision = "Squash merging unavailable"
		assessment.Reason = "Abgleich requires squash merging, which this repository has disabled."
		assessment.NextStep = "Ask a repository administrator to enable squash merging."
	case strategy.ReasonLabelAuthorizationRevoked:
		assessment.Decision = "Auto-merge needs to be requested again"
		assessment.Reason = "The `automerge` label is present, but GitHub's history doesn't show a fresh request after the last removal or cancellation."
		assessment.NextStep = "Remove the `automerge` label, wait at least one second, then add it again."
	case strategy.ReasonHistoryUnavailable:
		assessment.Decision = DecisionUnavailable
		assessment.Reason = "GitHub's event history is incomplete, so Abgleich can't verify the `automerge` request."
		assessment.NextStep = "Try `/ab status` again when GitHub's event history is available."
	case strategy.ReasonComparisonUnavailable:
		assessment.Decision = DecisionUnavailable
		assessment.Reason = "GitHub's branch comparison is unavailable, so Abgleich can't tell whether this PR needs a rebase."
		assessment.NextStep = "Try `/ab status` again when GitHub can compare the branches."
	case strategy.ReasonBranchCurrent:
		assessment.Decision = DecisionBranchCurrent
		assessment.Reason = "This PR includes all commits from the base branch."
		assessment.NextStep = "No rebase needed. GitHub manages the existing auto-merge request."
	case strategy.ReasonBranchBehind:
		assessment.Decision = DecisionBranchBehind
		assessment.Reason = "This PR is missing commits from the base branch. Abgleich would ask GitHub to rebase it."
		assessment.NextStep = "No new request needed. GitHub may still reject the rebase."
	}

	return assessment
}

func sameRepositorySettings(current, expected *github.Repository) bool {
	sameArchived := current.GetArchived() == expected.GetArchived()
	sameDisabled := current.GetDisabled() == expected.GetDisabled()
	sameAutoMerge := current.GetAllowAutoMerge() == expected.GetAllowAutoMerge()
	sameSquashMerge := current.GetAllowSquashMerge() == expected.GetAllowSquashMerge()

	return sameArchived && sameDisabled && sameAutoMerge && sameSquashMerge
}

func sameStatusEligibility(current, expected *github.PullRequest) bool {
	sameState := current.GetState() == expected.GetState()
	sameDraft := current.GetDraft() == expected.GetDraft()
	sameAuthor := current.GetUser().GetLogin() == expected.GetUser().GetLogin()
	sameHold := github.HasLabel(current.GetLabels(), strategy.HoldLabel) == github.HasLabel(expected.GetLabels(), strategy.HoldLabel)
	sameAutoMergeLabel := github.HasLabel(current.GetLabels(), strategy.AutoMergeLabel) == github.HasLabel(expected.GetLabels(), strategy.AutoMergeLabel)

	return sameState && sameDraft && sameAuthor && sameHold && sameAutoMergeLabel
}

func sameStatusMergeState(current, expected *github.PullRequest) bool {
	sameMergeable := current.GetMergeable() == expected.GetMergeable()
	sameMergeableState := current.GetMergeableState() == expected.GetMergeableState()
	sameAutoMerge := (current.GetAutoMerge() == nil) == (expected.GetAutoMerge() == nil)
	sameMergeMethod := current.GetAutoMerge().GetMergeMethod() == expected.GetAutoMerge().GetMergeMethod()

	return sameMergeable && sameMergeableState && sameAutoMerge && sameMergeMethod
}

func explainIneligible(pull *github.PullRequest) Assessment {
	if pull.GetState() != github.PullOpen {
		return Assessment{
			Policy: "PR eligibility", Decision: "Pull request is closed",
			Reason:   "Abgleich only automates merges for open PRs.",
			NextStep: "No action needed.",
		}
	}

	if pull.GetDraft() {
		return Assessment{
			Policy: "PR eligibility", Decision: "Draft pull request",
			Reason:   "Abgleich skips merge automation for drafts.",
			NextStep: "Mark this PR ready for review when you want automation to start.",
		}
	}

	return Assessment{
		Policy: "hold", Decision: "Merge automation is paused",
		Reason:   "The `hold` label pauses Abgleich. GitHub can still merge this PR if auto-merge is enabled.",
		NextStep: "Remove `hold` to resume automation. To stop an existing auto-merge request, disable it in GitHub.",
	}
}
