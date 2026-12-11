package main

import (
	"strings"
	"testing"

	"github.com/musey168/museloop/internal/config"
	"github.com/musey168/museloop/internal/harness/codex"
)

func TestSelectHarnessSelectsCodex(t *testing.T) {
	cfg := &config.Config{Harness: "codex", Codex: config.CodexConfig{Path: "codex"}}
	drv, err := selectHarness(cfg)
	if err != nil {
		t.Fatalf("选择 codex 应成功，得到：%v", err)
	}
	if _, ok := drv.(*codex.Driver); !ok {
		t.Fatalf("harness: codex 应选出 *codex.Driver，得到 %T", drv)
	}
}

func TestSelectHarnessRejectsUnknown(t *testing.T) {
	cfg := &config.Config{Harness: "openai"}
	drv, err := selectHarness(cfg)
	if err == nil {
		t.Fatalf("未知 harness 应拒绝启动")
	}
	if drv != nil {
		t.Fatalf("拒绝时不应返回 driver")
	}
	if !strings.Contains(err.Error(), "未知 harness") || !strings.Contains(err.Error(), "codex") {
		t.Errorf("错误应指出未知并列出可用值 codex，得到：%v", err)
	}
}
