// Package review composes optional code, security, test, and documentation reviews with GitHub verdicts.
// Module assembles the features and shares one workflow factory across them.
// Register adds /ab review. Each feature owns its prompt, model, command and job.
// The internal workflow coordinates consent, evidence collection, inference,
// and serialized publication.
package review
