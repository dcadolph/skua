package skua

import (
	"strings"
	"time"
)

// WarningVoice returns the flat line for the most severe active warning, the
// same in every voice: what it is, when it ends, and what to do.
// Watches and advisories do not count. The end time is spoken in zone. It
// reports false when no warning is active.
func WarningVoice(a Alerts, zone *time.Location) (Voice, bool) {
	for _, al := range a.Alerts {
		if !strings.Contains(strings.ToLower(al.Event), "warning") {
			continue
		}
		head := sentenceCase(al.Event)
		if al.Ends.IsZero() {
			head += " in effect."
		} else {
			head += " until " + al.Ends.In(zone).Format("3:04 PM") + "."
		}
		first, rest := splitSentence(strings.Join(strings.Fields(al.Instruction), " "))
		if first == "" {
			first = "Check the alert for what to do."
		}
		return Voice{Line: head + " " + first, Briefing: rest}, true
	}
	return Voice{}, false
}

// sentenceCase lowers every word after the first, so "Severe Thunderstorm
// Warning" reads as a sentence.
func sentenceCase(s string) string {
	s = strings.ToLower(strings.TrimSpace(s))
	if s == "" {
		return s
	}
	return strings.ToUpper(s[:1]) + s[1:]
}

// splitSentence returns the first sentence of s and the trimmed remainder.
func splitSentence(s string) (string, string) {
	if i := strings.Index(s, ". "); i >= 0 {
		return s[:i+1], strings.TrimSpace(s[i+2:])
	}
	return s, ""
}
