package web

import (
	"io/fs"
	"os/exec"
	"regexp"
	"strings"
	"testing"
)

func TestObsChartsLayer(t *testing.T) {
	node, err := exec.LookPath("node")
	if err != nil {
		t.Skip("node not installed")
	}
	if out, err := exec.Command(node, "obs_charts_test.js").CombinedOutput(); err != nil {
		t.Fatalf("obs charts: %v\n%s", err, out)
	}
}

func TestStatsPageLoadsChartLayerWithoutExternalScripts(t *testing.T) {
	page, err := fs.ReadFile(Files, "index.html")
	if err != nil {
		t.Fatal(err)
	}
	html := string(page)
	if strings.Contains(strings.ToLower(html), "echarts") {
		t.Fatal("index.html must not reference a chart library")
	}
	if m := regexp.MustCompile(`<script[^>]+src="(https?:)?//`).FindString(html); m != "" {
		t.Fatalf("index.html must not load external scripts: %s", m)
	}
	charts := strings.Index(html, `<script src="/app/obs-charts.js"></script>`)
	obs := strings.Index(html, `<script src="/app/observability.js"></script>`)
	if charts < 0 || obs < 0 || charts > obs {
		t.Fatal("obs-charts.js must be loaded before observability.js")
	}
	if !strings.Contains(html, `id="obsExpand"`) {
		t.Fatal("stats page needs the expand dialog container")
	}
}
