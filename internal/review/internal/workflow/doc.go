// Package workflow coordinates admission, inference, and publication for
// independent review commands. It rechecks human consent and PR revisions before
// sending source and publishing results. One factory owns the publication gate,
// which serializes final history checks and submission across features.
// Admission declines a new request when any requested feature already has
// pending work on the same PR. Accepted requests wake each feature's own job.
// Scheduled runs also reconcile outdated inline threads after draining the queue.
// Reviews and thread maintenance require both branches in the target repository;
// fork pull requests are ignored.
package workflow
