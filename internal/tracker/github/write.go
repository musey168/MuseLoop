package github

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"strconv"
	"strings"

	"github.com/musey168/museloop/internal/tracker"
)

// WriteState 把 issue 的 open / closed 状态写回 GitHub。
// 只接受 GitHub 原生状态值；关闭原因固定为 completed，重开不带原因。
func (a *Adapter) WriteState(ctx context.Context, id, state string) error {
	number := issueNumber(id)
	if number == "" {
		return &APIError{Kind: "payload", Message: "工单编号不能为空"}
	}

	var payload string
	switch strings.ToLower(strings.TrimSpace(state)) {
	case "open":
		payload = `{"state":"open"}`
	case "closed":
		payload = `{"state":"closed","state_reason":"completed"}`
	default:
		return &APIError{Kind: "payload", Message: fmt.Sprintf("GitHub 状态只支持 open / closed，收到 %q", state)}
	}

	path := "/repos/" + a.owner + "/" + a.repo + "/issues/" + url.PathEscape(number)
	_, err := a.client.send(ctx, http.MethodPatch, path, []byte(payload))
	return err
}

// WriteComment 在 issue 下发一条 Markdown 评论，返回平台评论 ID（十进制）。
func (a *Adapter) WriteComment(ctx context.Context, id, body string) (string, error) {
	number := issueNumber(id)
	if number == "" {
		return "", &APIError{Kind: "payload", Message: "工单编号不能为空"}
	}
	if strings.TrimSpace(body) == "" {
		return "", &APIError{Kind: "payload", Message: "评论内容不能为空"}
	}

	payload, err := json.Marshal(map[string]string{"body": body})
	if err != nil {
		return "", &APIError{Kind: "payload", Message: "编码评论失败：" + err.Error()}
	}
	path := "/repos/" + a.owner + "/" + a.repo + "/issues/" + url.PathEscape(number) + "/comments"
	resp, err := a.client.send(ctx, http.MethodPost, path, payload)
	if err != nil {
		return "", err
	}

	var created struct {
		ID int64 `json:"id"`
	}
	if err := json.Unmarshal(resp, &created); err != nil {
		return "", &APIError{Kind: "payload", Message: "解析评论创建响应失败：" + err.Error()}
	}
	if created.ID == 0 {
		return "", &APIError{Kind: "payload", Message: "GitHub 返回的评论缺少 ID"}
	}
	return strconv.FormatInt(created.ID, 10), nil
}

// issueNumber 从 "80" 或 "owner/repo#80" 取编号。
func issueNumber(id string) string {
	number := strings.TrimSpace(id)
	if i := strings.LastIndex(number, "#"); i >= 0 {
		number = number[i+1:]
	}
	return strings.TrimSpace(number)
}

var _ tracker.Writer = (*Adapter)(nil)
