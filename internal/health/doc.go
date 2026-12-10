// Package health registers the worker's health observers. The healthz check
// measures external connectivity. The livez and readyz checks report process
// health independently of job outcomes.
package health
