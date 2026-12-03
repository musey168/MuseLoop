package web

import (
	"strings"
	"testing"
)

func TestLoginPageAppliesThemeBeforeStyles(t *testing.T) {
	page := readThemeSource(t, "login.html")
	theme, styles := strings.Index(page, `<script src="/boot-theme.js`), strings.Index(page, `<link rel="stylesheet"`)
	if theme < 0 || styles < 0 {
		t.Fatal("login.html should load boot-theme.js and stylesheets")
	}
	if theme > styles {
		t.Error("login.html should apply the theme before requesting stylesheets")
	}
}
