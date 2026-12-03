package runtime

import (
	"context"
	"errors"
	"fmt"
	"mime"
	"net/http"
	"os"
	"path"
	"path/filepath"
	"strings"

	"agentflow/internal/domain"
)

// Workspace file access: pages the Agent opens as file:// are served to the
// user's own browser so they render natively, like dev servers. Paths are
// the ones the run browser sees (the host workspace) and must resolve inside
// that workspace.
const (
	workspaceFileOK          = 0
	workspaceFileMissing     = 44
	workspaceFileOutside     = 45
	workspaceFileDirectory   = 46 // a directory asked for without a trailing slash
	workspaceFileTooLarge    = 47
	workspaceFileNoIndexHTML = 48
)

func handleWorkspaceFile(ctx context.Context, runID, file string) (domain.BrowserState, error) {
	if !strings.HasPrefix(file, "/") || strings.ContainsRune(file, 0) {
		return domain.BrowserState{}, errors.New("无效的工作区文件路径")
	}
	endpoint, ok := devServerLookup(ctx, runID)
	if !ok {
		return domain.BrowserState{Available: false, Reason: "Agent 浏览器尚未启动：工作区文件预览需要它所在的执行环境"}, nil
	}
	if endpoint.Workspace == "" {
		return domain.BrowserState{Available: true, Kind: endpoint.Kind, Reason: "无法确定 Agent 浏览器的工作区目录"}, nil
	}
	body, code := serveWorkspaceFile(endpoint.Workspace, file, DevServerBodyLimit)
	text := func(status int, message string) (domain.BrowserState, error) {
		return domain.BrowserState{Available: true, Kind: endpoint.Kind, HTTP: &domain.BrowserHTTPResponse{
			Status: status, Header: map[string][]string{"Content-Type": {"text/plain; charset=utf-8"}}, Body: []byte(message),
		}}, nil
	}
	switch code {
	case workspaceFileOK:
	case workspaceFileMissing:
		return text(http.StatusNotFound, "文件不存在："+file)
	case workspaceFileOutside:
		return text(http.StatusForbidden, "只能预览工作区内的文件")
	case workspaceFileDirectory:
		// The gateway adds the slash, so relative links resolve in the directory.
		return domain.BrowserState{Available: true, Kind: endpoint.Kind, HTTP: &domain.BrowserHTTPResponse{Status: http.StatusMovedPermanently}}, nil
	case workspaceFileNoIndexHTML:
		return text(http.StatusNotFound, "目录下没有 index.html："+file)
	case workspaceFileTooLarge:
		return domain.BrowserState{Available: true, Kind: endpoint.Kind, Reason: fmt.Sprintf("文件超过 %d MB，预览暂不支持", DevServerBodyLimit>>20)}, nil
	}
	name := file
	if strings.HasSuffix(name, "/") {
		name += "index.html"
	}
	contentType := mime.TypeByExtension(path.Ext(name))
	if contentType == "" {
		contentType = http.DetectContentType(body)
	}
	return domain.BrowserState{Available: true, Kind: endpoint.Kind, HTTP: &domain.BrowserHTTPResponse{
		Status: http.StatusOK, Header: map[string][]string{"Content-Type": {contentType}}, Body: body,
	}}, nil
}

// serveWorkspaceFile resolves symlinks before the containment check, and a
// directory serves its index.html.
func serveWorkspaceFile(root, file string, limit int64) ([]byte, int) {
	realRoot, err := filepath.EvalSymlinks(root)
	if err != nil {
		return nil, workspaceFileMissing
	}
	inside := func(p string) bool {
		rel, err := filepath.Rel(realRoot, p)
		return err == nil && rel != ".." && !strings.HasPrefix(rel, ".."+string(filepath.Separator))
	}
	real, err := filepath.EvalSymlinks(filepath.FromSlash(file))
	if err != nil {
		return nil, workspaceFileMissing
	}
	if !inside(real) {
		return nil, workspaceFileOutside
	}
	info, err := os.Stat(real)
	if err != nil {
		return nil, workspaceFileMissing
	}
	if info.IsDir() {
		if !strings.HasSuffix(file, "/") {
			return nil, workspaceFileDirectory
		}
		index, err := filepath.EvalSymlinks(filepath.Join(real, "index.html"))
		if err != nil {
			return nil, workspaceFileNoIndexHTML
		}
		if !inside(index) {
			return nil, workspaceFileOutside
		}
		if info, err = os.Stat(index); err != nil {
			return nil, workspaceFileNoIndexHTML
		}
		real = index
	}
	if !info.Mode().IsRegular() {
		return nil, workspaceFileMissing
	}
	if info.Size() > limit {
		return nil, workspaceFileTooLarge
	}
	body, err := os.ReadFile(real)
	if err != nil {
		return nil, workspaceFileMissing
	}
	return body, workspaceFileOK
}
