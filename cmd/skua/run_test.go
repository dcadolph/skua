package main

import (
	"bytes"
	"errors"
	"fmt"
	"strings"
	"testing"

	"github.com/google/go-cmp/cmp"
)

// testFeeds returns feeds that echo what they were asked for, or fail when err is set.
func testFeeds(err error) feeds {
	point := func(name string) pointFunc {
		return func(lat, lon float64) (string, error) {
			if err != nil {
				return "", err
			}
			return fmt.Sprintf(`{"feed":%q,"lat":%g,"lon":%g}`, name, lat, lon), nil
		}
	}
	return feeds{
		forecast: point("forecast"), alerts: point("alerts"), air: point("air"),
		marine: point("marine"), tides: point("tides"), lightning: point("lightning"),
		aurora: point("aurora"),
		radar: func() (string, error) {
			if err != nil {
				return "", err
			}
			return `{"feed":"radar"}`, nil
		},
	}
}

func TestRun(t *testing.T) {
	t.Parallel()
	tests := []struct {
		WantStdout string
		WantStderr string
		FeedErr    error
		Args       []string
		WantCode   int
	}{{ // Test 0: Forecast prints compact JSON.
		Args: []string{"forecast", "--lat", "30.27", "--lon", "-97.74"}, WantCode: codeOK,
		WantStdout: `{"feed":"forecast","lat":30.27,"lon":-97.74}` + "\n",
	}, { // Test 1: Pretty indents the JSON.
		Args: []string{"alerts", "--lat", "1", "--lon", "2", "--pretty"}, WantCode: codeOK,
		WantStdout: "{\n  \"feed\": \"alerts\",\n  \"lat\": 1,\n  \"lon\": 2\n}\n",
	}, { // Test 2: Every point feed is reachable.
		Args: []string{"lightning", "--lat", "0", "--lon", "0"}, WantCode: codeOK,
		WantStdout: `{"feed":"lightning","lat":0,"lon":0}` + "\n",
	}, { // Test 3: Radar takes no place.
		Args: []string{"radar"}, WantCode: codeOK, WantStdout: `{"feed":"radar"}` + "\n",
	}, { // Test 4: No command prints usage to stderr.
		Args: nil, WantCode: codeUsage, WantStderr: "skua prints",
	}, { // Test 5: Help prints usage to stdout.
		Args: []string{"help"}, WantCode: codeOK, WantStdout: usage,
	}, { // Test 6: A point feed without a place is a usage error.
		Args: []string{"air", "--lat", "1"}, WantCode: codeUsage, WantStderr: "needs --lat and --lon",
	}, { // Test 7: An out-of-range coordinate is a usage error.
		Args: []string{"tides", "--lat", "91", "--lon", "0"}, WantCode: codeUsage,
		WantStderr: "coordinate out of range",
	}, { // Test 8: An unknown command lists the real ones.
		Args: []string{"snow"}, WantCode: codeUsage, WantStderr: "air, alerts, aurora",
	}, { // Test 9: An unknown flag is a usage error.
		Args: []string{"forecast", "--city", "austin"}, WantCode: codeUsage, WantStderr: "usage",
	}, { // Test 10: A stray argument is a usage error.
		Args: []string{"radar", "extra"}, WantCode: codeUsage, WantStderr: `unexpected argument "extra"`,
	}, { // Test 11: A failing feed exits with the feed code.
		Args: []string{"marine", "--lat", "1", "--lon", "1"}, FeedErr: errors.New("down"),
		WantCode: codeFeed, WantStderr: "feed: marine: down",
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			var stdout, stderr bytes.Buffer
			code := run(test.Args, &stdout, &stderr, testFeeds(test.FeedErr))
			if diff := cmp.Diff(test.WantCode, code); diff != "" {
				t.Errorf("code mismatch (-want +got):\n%s", diff)
			}
			if test.WantStdout != "" || code == codeOK {
				if diff := cmp.Diff(test.WantStdout, stdout.String()); diff != "" {
					t.Errorf("stdout mismatch (-want +got):\n%s", diff)
				}
			}
			if !strings.Contains(stderr.String(), test.WantStderr) {
				t.Errorf("stderr %q does not contain %q", stderr.String(), test.WantStderr)
			}
		})
	}
}

// testBrokenWriter fails every write.
type testBrokenWriter struct{}

// Write returns an error for any input.
func (testBrokenWriter) Write([]byte) (int, error) { return 0, errors.New("closed") }

func TestWriteFails(t *testing.T) {
	t.Parallel()
	var stderr bytes.Buffer
	code := write(testBrokenWriter{}, &stderr, `{}`, false)
	if diff := cmp.Diff(codeFeed, code); diff != "" {
		t.Errorf("code mismatch (-want +got):\n%s", diff)
	}
	if !strings.Contains(stderr.String(), "write: closed") {
		t.Errorf("stderr %q does not name the write failure", stderr.String())
	}
}

func TestWriteBadJSON(t *testing.T) {
	t.Parallel()
	var stdout, stderr bytes.Buffer
	code := write(&stdout, &stderr, "{not json", true)
	if diff := cmp.Diff(codeFeed, code); diff != "" {
		t.Errorf("code mismatch (-want +got):\n%s", diff)
	}
	if !strings.Contains(stderr.String(), "indent") {
		t.Errorf("stderr %q does not name the indent failure", stderr.String())
	}
}
