package main

import (
	"bytes"
	"errors"
	"fmt"
	"io"
	"strings"
	"testing"
	"time"

	"github.com/google/go-cmp/cmp"
)

// testRainLog is a log with a dry call the station reports bear out and one still pending.
const testRainLog = `{"at":"2026-12-17T10:30:00Z","outlook":"dry","through":"2026-12-17T11:30:00Z",` +
	`"station":{"id":"KXYZ","km":8,"reports":["METAR KXYZ 171053Z 18008KT 10SM CLR RMK AO2"]}}
{"at":"2026-12-17T12:00:00Z","outlook":"dry","through":"2026-12-17T13:00:00Z",` +
	`"station":{"id":"KXYZ","km":8,"reports":["METAR KXYZ 171153Z 18008KT 10SM CLR RMK AO2"]}}
`

// testRainFeeds returns feeds whose rain log holds log, or fails to open with err, and
// records the path asked for.
func testRainFeeds(log string, err error, asked *string) feeds {
	f := testFeeds(nil)
	f.rainLog = func(path string) (io.ReadCloser, error) {
		*asked = path
		if err != nil {
			return nil, err
		}
		return io.NopCloser(strings.NewReader(log)), nil
	}
	f.now = func() time.Time { return time.Date(2026, 12, 17, 13, 0, 0, 0, time.UTC) }
	return f
}

func TestRainScore(t *testing.T) {
	t.Parallel()
	tests := []struct {
		WantStdout string
		WantStderr string
		WantPath   string
		Log        string
		OpenErr    error
		Args       []string
		WantCode   int
	}{{ // Test 0: The score counts one dry call borne out and one pending.
		Args: []string{"rainscore", "--log", "/tmp/x.jsonl"}, Log: testRainLog, WantCode: codeOK,
		WantPath: "/tmp/x.jsonl",
		WantStdout: `{"from":"2026-12-10T13:00:00Z","to":"2026-12-17T13:00:00Z","calls":2,"unknown":0,` +
			`"pending":1,"hits":0,"falseAlarms":0,"misses":0,"correctDry":1,"caught":null,"trusted":null,` +
			`"startError":{"count":0,"medianMinutes":0,"meanAbsMinutes":0},"wrong":[]}` + "\n",
	}, { // Test 1: With no --log it reads the Mac app's log.
		Args: []string{"rainscore", "--days", "1"}, Log: "", WantCode: codeOK,
		WantPath: defaultRainLog,
	}, { // Test 2: Days below one is a usage error.
		Args: []string{"rainscore", "--days", "0"}, WantCode: codeUsage, WantStderr: "--days",
	}, { // Test 3: A stray argument is a usage error.
		Args: []string{"rainscore", "extra"}, WantCode: codeUsage, WantStderr: `unexpected argument "extra"`,
	}, { // Test 4: A log that will not open exits with the feed code.
		Args: []string{"rainscore", "--log", "/nope"}, OpenErr: errors.New("missing"),
		WantCode: codeFeed, WantStderr: "rain log: missing", WantPath: "/nope",
	}, { // Test 5: A broken log exits with the feed code.
		Args: []string{"rainscore", "--log", "/x"}, Log: "{oops\n",
		WantCode: codeFeed, WantStderr: "rain log: line 1", WantPath: "/x",
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			var stdout, stderr bytes.Buffer
			var asked string
			code := run(test.Args, &stdout, &stderr, testRainFeeds(test.Log, test.OpenErr, &asked))
			if diff := cmp.Diff(test.WantCode, code); diff != "" {
				t.Errorf("code mismatch (-want +got):\n%s", diff)
			}
			if test.WantStdout != "" {
				if diff := cmp.Diff(test.WantStdout, stdout.String()); diff != "" {
					t.Errorf("stdout mismatch (-want +got):\n%s", diff)
				}
			}
			if !strings.Contains(stderr.String(), test.WantStderr) {
				t.Errorf("stderr %q does not contain %q", stderr.String(), test.WantStderr)
			}
			if !strings.HasSuffix(asked, test.WantPath) {
				t.Errorf("opened %q, want a path ending in %q", asked, test.WantPath)
			}
		})
	}
}
