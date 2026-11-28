package routes

import (
	"encoding/json"
	"net/http"
	"testing"
	"time"

	"github.com/pocketbase/dbx"

	"pocketbase/services/live"
)

func TestTrailLiveCreateReportReplayIsIdempotent(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	now := time.Date(2026, 11, 19, 10, 0, 0, 0, time.UTC)
	handler := NewTrailLiveHandler(live.NewTrailLiveHub())
	handler.Now = func() time.Time { return now }

	payload := `{"trailId":"trail-bucegi","category":"bear","note":"Urs lângă potecă","lat":45.40812,"lon":25.54231,"ele":1950}`

	st1, raw1 := invokeLiveHandler(t, app, handler.CreateReport, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/reports",
		body:       payload,
		secret:     testLiveSecret,
		deviceHash: "device-replay-1",
	})
	if st1 != http.StatusOK {
		t.Fatalf("first CreateReport = %d: %s", st1, raw1)
	}
	var resp1 struct {
		Report TrailReportDto `json:"report"`
	}
	if err := json.Unmarshal(raw1, &resp1); err != nil {
		t.Fatalf("unmarshal resp1: %v", err)
	}

	// Replay the exact same report from the same device (e.g. offline outbox retry).
	now = now.Add(30 * time.Second)
	st2, raw2 := invokeLiveHandler(t, app, handler.CreateReport, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/reports",
		body:       payload,
		secret:     testLiveSecret,
		deviceHash: "device-replay-1",
	})
	if st2 != http.StatusOK {
		t.Fatalf("replayed CreateReport = %d: %s", st2, raw2)
	}
	var resp2 struct {
		Report TrailReportDto `json:"report"`
	}
	if err := json.Unmarshal(raw2, &resp2); err != nil {
		t.Fatalf("unmarshal resp2: %v", err)
	}

	if resp2.Report.ID != resp1.Report.ID {
		t.Fatalf("replayed report created duplicate id %q, want %q", resp2.Report.ID, resp1.Report.ID)
	}
	if resp2.Report.ConfirmCount != 1 {
		t.Fatalf("replayed report confirmCount = %d, want 1", resp2.Report.ConfirmCount)
	}

	reports, err := app.FindRecordsByFilter("trail_reports", "trail_id = {:tid}", "", -1, 0, dbx.Params{"tid": "trail-bucegi"})
	if err != nil {
		t.Fatalf("query trail_reports: %v", err)
	}
	if len(reports) != 1 {
		t.Fatalf("trail_reports row count = %d, want 1", len(reports))
	}

	votes, err := app.FindRecordsByFilter("trail_report_votes", "report_id = {:rid}", "", -1, 0, dbx.Params{"rid": resp1.Report.ID})
	if err != nil {
		t.Fatalf("query trail_report_votes: %v", err)
	}
	if len(votes) != 1 {
		t.Fatalf("trail_report_votes row count = %d, want 1", len(votes))
	}
}

func TestTrailLiveVoteReportReplayIsIdempotent(t *testing.T) {
	app := newRemoteRealSchemaApp(t)
	t.Setenv("POCKETBASE_PROXY_SECRET", testLiveSecret)

	now := time.Date(2026, 11, 19, 10, 0, 0, 0, time.UTC)
	handler := NewTrailLiveHandler(live.NewTrailLiveHub())
	handler.Now = func() time.Time { return now }

	stCreate, rawCreate := invokeLiveHandler(t, app, handler.CreateReport, liveCallOptions{
		method:     http.MethodPost,
		target:     "/live/reports",
		body:       `{"trailId":"trail-fagaras","category":"fallen_tree_terrain","note":"Copac căzut","lat":45.601,"lon":24.612}`,
		secret:     testLiveSecret,
		deviceHash: "device-author",
	})
	if stCreate != http.StatusOK {
		t.Fatalf("CreateReport = %d: %s", stCreate, rawCreate)
	}
	var created struct {
		Report TrailReportDto `json:"report"`
	}
	if err := json.Unmarshal(rawCreate, &created); err != nil {
		t.Fatalf("unmarshal created: %v", err)
	}
	reportID := created.Report.ID

	// Second device posts the same vote twice (simulated outbox replay).
	for attempt := 1; attempt <= 2; attempt++ {
		now = now.Add(15 * time.Second)
		stVote, rawVote := invokeLiveHandler(t, app, handler.VoteReport, liveCallOptions{
			method:     http.MethodPost,
			target:     "/live/reports/" + reportID + "/vote",
			body:       `{"vote":"confirm"}`,
			secret:     testLiveSecret,
			deviceHash: "device-voter",
			pathValues: map[string]string{"id": reportID},
		})
		if stVote != http.StatusOK {
			t.Fatalf("VoteReport attempt %d = %d: %s", attempt, stVote, rawVote)
		}
		var voted struct {
			Report TrailReportDto `json:"report"`
		}
		if err := json.Unmarshal(rawVote, &voted); err != nil {
			t.Fatalf("unmarshal voted attempt %d: %v", attempt, err)
		}
		if voted.Report.ConfirmCount != 2 {
			t.Fatalf("attempt %d confirmCount = %d, want 2", attempt, voted.Report.ConfirmCount)
		}
	}

	voterRows, err := app.FindRecordsByFilter(
		"trail_report_votes",
		"report_id = {:rid} && device_hash = {:dh}",
		"",
		-1,
		0,
		dbx.Params{"rid": reportID, "dh": "device-voter"},
	)
	if err != nil {
		t.Fatalf("query voter rows: %v", err)
	}
	if len(voterRows) != 1 {
		t.Fatalf("voter row count = %d, want 1", len(voterRows))
	}

	allRows, err := app.FindRecordsByFilter(
		"trail_report_votes",
		"report_id = {:rid}",
		"",
		-1,
		0,
		dbx.Params{"rid": reportID},
	)
	if err != nil {
		t.Fatalf("query all vote rows: %v", err)
	}
	if len(allRows) != 2 {
		t.Fatalf("total vote rows = %d, want 2 (author + voter)", len(allRows))
	}
}
