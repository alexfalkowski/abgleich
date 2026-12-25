package summarise

import (
	"github.com/alexfalkowski/abgleich/internal/ai"
	"github.com/alexfalkowski/abgleich/internal/markdown"
	"github.com/alexfalkowski/go-service/v4/net/url"
	"github.com/alexfalkowski/go-service/v4/strings"
)

const (
	maxSummaryChanges   = 3
	maxSummaryLocations = 3
)

func reply(task *summaryTask, completion *ai.Completion, files []changedFile) (string, error) {
	text, limits, _ := strings.Cut(completion.Text, "\nLimits:")
	text, locations := summaryLocations(text, files, task.repository.GetFullName(), task.pullRequest.GetHead().GetSHA())
	text, changes := summaryChanges(text)

	return markdown.Render(summaryTemplates, "summary.md.tmpl", summaryComment{
		Completion:       completion,
		HeadSHA:          task.pullRequest.GetHead().GetSHA(),
		CommandCommentID: task.commandComment.GetID(),
		Text:             text,
		Changes:          changes,
		Locations:        locations,
		Limits:           strings.TrimSpace(limits),
	})
}

func summaryChanges(text string) (string, []string) {
	intro, section, found := strings.Cut(strings.TrimSpace(text), "\nChanges:\n")
	if !found {
		return text, nil
	}

	changes := make([]string, 0, maxSummaryChanges)
	for line := range strings.SplitSeq(strings.TrimSpace(section), "\n") {
		change := strings.TrimSpace(line)
		if len(changes) == maxSummaryChanges || strings.IsEmpty(change) {
			return text, nil
		}
		changes = append(changes, change)
	}

	return strings.TrimSpace(intro), changes
}

func summaryLocations(text string, files []changedFile, repository, sha string) (string, []summaryLocation) {
	intro, section, found := strings.Cut(strings.TrimSpace(text), "Where to look:")
	if !found {
		return text, nil
	}

	available := make(map[string]bool, len(files))

	for _, file := range files {
		available[file.Filename] = true
	}

	locations := make([]summaryLocation, 0, maxSummaryLocations)

	for line := range strings.SplitSeq(strings.TrimSpace(section), "\n") {
		if len(locations) == maxSummaryLocations {
			return text, nil
		}
		path, description, ok := strings.Cut(strings.TrimSpace(line), ": ")
		if !ok || strings.IsEmpty(path) || strings.IsEmpty(strings.TrimSpace(description)) {
			return text, nil
		}

		if !available[path] {
			return text, nil
		}

		link := url.URL{
			Scheme: "https",
			Host:   "github.com",
			Path:   strings.Concat("/", repository, "/blob/", sha, "/", path),
		}

		linkURL := strings.NewReplacer("(", "%28", ")", "%29").Replace(link.String())

		locations = append(locations, summaryLocation{
			Path:        path,
			URL:         linkURL,
			Description: strings.TrimSpace(description),
		})
	}

	return strings.TrimSpace(intro), locations
}
