include bin/build/make/help.mak
include bin/build/make/http.mak
include bin/build/make/git.mak
include bin/build/make/claude.mak
include bin/build/make/codex.mak

# Run Dependabot and labeled merge policy features.
features-merges:
	@$(MAKE) features tags="@merges"

# Run Dependabot merge policy features.
features-dependabot:
	@$(MAKE) features tags="@dependabot"

# Run labeled merge policy features.
features-labels:
	@$(MAKE) features tags="@labels"

# Run help, automerge, and status comment command features.
features-commands:
	@$(MAKE) features tags="@commands and not (@summaries or @reactions or @codereview or @secreview or @testreview or @docreview)"

# Run code-review and shared review workflow features, including source access.
features-codereview:
	@$(MAKE) features tags="@codereview"

# Run code-review source, finding placement, and verdict features.
features-codereview-results:
	@$(MAKE) features tags="@codereview and @review-results"

# Run the remaining code-review command and lifecycle features.
features-codereview-workflow:
	@$(MAKE) features tags="@codereview and not @review-results"

# Run code-review dependency source and guidance features.
features-codereview-dependencies:
	@$(MAKE) features tags="@codereview and @review-results and @review-dependencies"

# Run code-review result history and follow-up features.
features-codereview-followups:
	@$(MAKE) features tags="@codereview and @review-results and @review-history"

# Run code-review source inspection, finding, and verdict features.
features-codereview-findings:
	@$(MAKE) features tags="@codereview and @review-results and not (@review-dependencies or @review-history)"

# Run code-review request and authorization features.
features-codereview-requests:
	@$(MAKE) features tags="@codereview and not @review-results and @review-requests"

# Run the remaining code-review processing and lifecycle features.
features-codereview-processing:
	@$(MAKE) features tags="@codereview and not (@review-results or @review-requests)"

# Run code-review inference, queue, recovery, and reporting features.
features-codereview-execution:
	@$(MAKE) features tags="@codereview and not (@review-results or @review-requests or @review-threads)"

# Run code-review conversation maintenance features.
features-codereview-threads:
	@$(MAKE) features tags="@codereview and @review-threads and not (@review-results or @review-requests)"

# Run security-review and shared review workflow features, including source access.
features-secreview:
	@$(MAKE) features tags="@secreview"

# Run security-review source, finding, and verdict features.
features-secreview-results:
	@$(MAKE) features tags="@secreview and @review-results"

# Run security-review command and lifecycle features.
features-secreview-workflow:
	@$(MAKE) features tags="@secreview and not @review-results"

# Run test-quality review and shared review workflow features.
features-testreview:
	@$(MAKE) features tags="@testreview"

# Run documentation review and shared review workflow features.
features-docreview:
	@$(MAKE) features tags="@docreview"

# Run summary and comment reaction features.
features-summaries:
	@$(MAKE) features tags="@summaries or @reactions"

# Run reconciliation, recovery, scheduling, and shared installation features.
features-reconciliation:
	@$(MAKE) features tags="@reconciliation"

# Run event-triggered reconciliation and CI completion features.
features-reconciliation-events:
	@$(MAKE) features tags="@reconciliation and @reconciliation-events"

# Run scheduled reconciliation, recovery, and shared installation features.
features-reconciliation-sweeps:
	@$(MAKE) features tags="@reconciliation and not @reconciliation-events"

# Run the remaining worker, configuration, and health features.
features-worker:
	@$(MAKE) features tags="not (@merges or @commands or @summaries or @reconciliation)"

# Stage coverage profiles in an isolated CircleCI workspace partition (set partition to the feature group).
coverage-workspace-stage:
	@./scripts/coverage-workspace stage "$(partition)"

# Restore staged CircleCI coverage profiles to test/reports for merging.
coverage-workspace-restore:
	@./scripts/coverage-workspace restore
