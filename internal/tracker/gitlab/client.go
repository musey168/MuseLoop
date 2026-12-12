package gitlab

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
)

const (
	defaultBaseURL    = "https://gitlab.com"
	apiPrefix         = "/api/v4"
	defaultMaxPages   = 100 // 分页上限：每页 100，最多 10000 张；大项目可用 MaxPages 调高，达上限有可见告警
	defaultMaxRetries = 3   // 重试上限：失败后再打 3 次即放弃，防无限打接口
	perPage           = 100
	maxErrorBody      = 512
	maxRetryAfter     = 60 * time.Second // 单次等待上限，防被 Retry-After 拖住
)

// APIError.Kind 的取值。统一常量，避免裸字符串散落各处拼错。
const (
	KindAuth        = "auth"
	KindNotFound    = "not_found"
	KindRateLimited = "rate_limited"
	KindPayload     = "payload"
	KindTransport   = "transport"
	KindServer      = "server"
)

// APIError 是 GitLab 接口返回的、已分类的错误。绝不含 token。
type APIError struct {
	Status  int    // HTTP 状态码；传输错误时为 0
	Kind    string // KindAuth / KindNotFound / KindRateLimited / KindPayload / KindTransport / KindServer
	Message string // 中文说明，不含凭据
}

func (e *APIError) Error() string { return e.Message }

// PaginationWarning 表示分页翻到上限、最后一页仍是整页：结果可能被截断、有遗漏。
// 它不是致命错误——已拉到的数据仍可用，调用方应记录可见告警并按部分数据继续，避免静默丢数据。
type PaginationWarning struct {
	Resource string // 分页的资源名，如「issue 列表」/「issue 评论」
	Project  string // 项目路径（可空）
	IID      string // 工单编号（notes 分页时填，可空）
	Pages    int    // 已翻页数（等于上限）
	PerPage  int    // 每页条数
}

func (w *PaginationWarning) Error() string {
	loc := ""
	if w.Project != "" {
		loc += "，项目 " + w.Project
	}
	if w.IID != "" {
		loc += "，工单 #" + w.IID
	}
	return fmt.Sprintf("分页达上限（%s 已翻 %d 页 × 每页 %d 条%s），结果可能不完整、有遗漏", w.Resource, w.Pages, w.PerPage, loc)
}

// Client 是 GitLab REST v4 客户端。读请求带重试与上限；写请求只发一次，避免重复评论。
type Client struct {
	BaseURL    string // 站点根地址，默认 https://gitlab.com；可带 /api/v4 后缀
	Token      string
	UserAgent  string
	HTTP       *http.Client
	MaxPages   int
	MaxRetries *int // nil 用默认 3 次；指向 0 表示不重试；n 表示重试 n 次
	Backoff    []time.Duration
}

// site 是从站点根地址解析出的 scheme/host[:port]/子路径。
type site struct {
	scheme  string
	host    string // host[:port]
	subpath string // "" 或 "/gitlab"
}

// authority 是工单号里的实例部分：host[:port] + 子路径（自建多实例/子路径时用于区分）。
func (s site) authority() string { return s.host + s.subpath }

// repoBase 是仓库地址的实例前缀：scheme://host[:port] + 子路径。
func (s site) repoBase() string { return s.scheme + "://" + s.host + s.subpath }

// parseSite 从站点根地址推导 scheme/host[:port]/子路径。空串用默认 https://gitlab.com。
// 支持 http://gitlab.example.com:8080/gitlab 这类自建地址；末尾的 /api/v4 会被剥掉。
func parseSite(raw string) site {
	s := strings.TrimSpace(raw)
	if s == "" {
		s = defaultBaseURL
	}
	if !strings.Contains(s, "://") {
		s = "https://" + s
	}
	u, err := url.Parse(s)
	if err != nil || u.Host == "" {
		return site{scheme: "https", host: "gitlab.com"}
	}
	scheme := u.Scheme
	if scheme == "" {
		scheme = "https"
	}
	subpath := strings.TrimRight(u.Path, "/")
	subpath = strings.TrimSuffix(subpath, apiPrefix)
	subpath = strings.TrimRight(subpath, "/")
	if subpath != "" && !strings.HasPrefix(subpath, "/") {
		subpath = "/" + subpath
	}
	return site{scheme: scheme, host: u.Host, subpath: subpath}
}

// rawBase 返回配置的站点根地址（去尾部斜杠），空则默认。
func (c *Client) rawBase() string {
	base := strings.TrimSpace(c.BaseURL)
	if base == "" {
		base = defaultBaseURL
	}
	return strings.TrimRight(base, "/")
}

// apiBase 返回拼好的 REST 根地址：站点根 + /api/v4，已是 /api/v4 结尾则原样保留。
func (c *Client) apiBase() string {
	base := c.rawBase()
	if strings.HasSuffix(base, apiPrefix) {
		return base
	}
	return base + apiPrefix
}

func (c *Client) httpClient() *http.Client {
	if c.HTTP != nil {
		return c.HTTP
	}
	return &http.Client{Timeout: 30 * time.Second}
}

func (c *Client) maxPages() int {
	if c.MaxPages > 0 {
		return c.MaxPages
	}
	return defaultMaxPages
}

func (c *Client) maxRetries() int {
	if c.MaxRetries == nil {
		return defaultMaxRetries
	}
	if *c.MaxRetries < 0 {
		return 0
	}
	return *c.MaxRetries
}

func (c *Client) backoff() []time.Duration {
	if len(c.Backoff) > 0 {
		return c.Backoff
	}
	return []time.Duration{time.Second, 2 * time.Second, 4 * time.Second}
}

// get 发起一次带重试的 GET；重试只针对可恢复错误（断连、5xx、限流），有严格上限。
func (c *Client) get(ctx context.Context, path string, params url.Values) ([]byte, error) {
	retries := c.maxRetries()
	schedule := c.backoff()
	var lastErr error
	for attempt := 0; attempt <= retries; attempt++ {
		body, retryAfter, err := c.do(ctx, http.MethodGet, path, params, nil)
		if err == nil {
			return body, nil
		}
		lastErr = err
		if !retryable(err) || attempt == retries {
			break
		}
		wait := schedule[min(attempt, len(schedule)-1)]
		if retryAfter > 0 {
			wait = min(retryAfter, maxRetryAfter)
		}
		if err := sleepContext(ctx, wait); err != nil {
			return nil, err
		}
	}
	return nil, lastErr
}

// send 发起一次写请求（POST / PUT），不重试：评论创建不是幂等的，重试可能发两条。
func (c *Client) send(ctx context.Context, method, path string, payload []byte) ([]byte, error) {
	body, _, err := c.do(ctx, method, path, nil, payload)
	return body, err
}

func (c *Client) do(ctx context.Context, method, path string, params url.Values, payload []byte) ([]byte, time.Duration, error) {
	u := c.apiBase() + path
	if len(params) > 0 {
		u += "?" + params.Encode()
	}
	var body io.Reader
	if payload != nil {
		body = bytes.NewReader(payload)
	}
	req, err := http.NewRequestWithContext(ctx, method, u, body)
	if err != nil {
		return nil, 0, &APIError{Kind: KindTransport, Message: "构造请求失败：" + err.Error()}
	}
	req.Header.Set("Accept", "application/json")
	if c.UserAgent != "" {
		req.Header.Set("User-Agent", c.UserAgent)
	}
	// GitLab 用 PRIVATE-TOKEN 头携带访问令牌，而不是 Authorization: Bearer。
	if c.Token != "" {
		req.Header.Set("PRIVATE-TOKEN", c.Token)
	}
	if payload != nil {
		req.Header.Set("Content-Type", "application/json")
	}

	resp, err := c.httpClient().Do(req)
	if err != nil {
		return nil, 0, &APIError{Kind: KindTransport, Message: "请求 GitLab 失败：" + sanitizeTransport(err)}
	}
	defer resp.Body.Close() //nolint:errcheck // 响应已读完，关闭错误无关紧要

	if resp.StatusCode >= 200 && resp.StatusCode < 300 {
		body, err := io.ReadAll(resp.Body)
		if err != nil {
			return nil, 0, &APIError{Kind: KindTransport, Status: resp.StatusCode, Message: "读取响应失败：" + err.Error()}
		}
		return body, 0, nil
	}

	snippet, _ := io.ReadAll(io.LimitReader(resp.Body, maxErrorBody))
	_, _ = io.Copy(io.Discard, resp.Body)
	detail := strings.TrimSpace(string(snippet))
	return nil, retryAfter(resp), classifyError(resp, detail)
}

// retryAfter 解析 Retry-After（秒）；无法解析返回 0。
func retryAfter(resp *http.Response) time.Duration {
	if v := resp.Header.Get("Retry-After"); v != "" {
		if n, err := strconv.Atoi(strings.TrimSpace(v)); err == nil && n > 0 {
			return time.Duration(n) * time.Second
		}
	}
	return 0
}

func classifyError(resp *http.Response, detail string) error {
	status := resp.StatusCode
	lower := strings.ToLower(detail)
	switch {
	case status == http.StatusUnauthorized:
		return &APIError{Status: status, Kind: KindAuth, Message: "GitLab 认证失败（401）：token 无效或过期。读公开项目可匿名，写操作必须带有效 PRIVATE-TOKEN"}
	case status == http.StatusForbidden:
		if resp.Header.Get("RateLimit-Remaining") == "0" || strings.Contains(lower, "rate limit") {
			return &APIError{Status: status, Kind: KindRateLimited, Message: "GitLab 触发限流（403）：请求过于频繁，稍后重试"}
		}
		return &APIError{Status: status, Kind: KindAuth, Message: "GitLab 权限不足（403）：token 缺少该项目的读/写权限"}
	case status == http.StatusNotFound:
		return &APIError{Status: status, Kind: KindNotFound, Message: "GitLab 资源不存在（404）：检查项目路径或编号，或 token 无权访问"}
	case status == http.StatusTooManyRequests:
		return &APIError{Status: status, Kind: KindRateLimited, Message: "GitLab 触发限流（429）：请求过于频繁，稍后重试"}
	case status >= 500:
		return &APIError{Status: status, Kind: KindServer, Message: fmt.Sprintf("GitLab 服务端错误（%d）", status)}
	default:
		return &APIError{Status: status, Kind: KindPayload, Message: fmt.Sprintf("GitLab 返回异常状态（%d）：%s", status, detail)}
	}
}

// retryable 判断错误是否值得重试：断连、服务端错误、限流可重试；认证/不存在等不重试。
func retryable(err error) bool {
	var apiErr *APIError
	if !asAPIError(err, &apiErr) {
		return false
	}
	switch apiErr.Kind {
	case KindTransport, KindServer, KindRateLimited:
		return true
	default:
		return false
	}
}

func asAPIError(err error, target **APIError) bool {
	for err != nil {
		if e, ok := err.(*APIError); ok {
			*target = e
			return true
		}
		u, ok := err.(interface{ Unwrap() error })
		if !ok {
			return false
		}
		err = u.Unwrap()
	}
	return false
}

// sanitizeTransport 只保留可读原因，避免把请求头等敏感信息带进日志。
func sanitizeTransport(err error) string {
	msg := err.Error()
	if strings.Contains(strings.ToLower(msg), "eof") {
		return "连接被中断（EOF），可能是网络抖动或代理问题"
	}
	if strings.Contains(strings.ToLower(msg), "tls") || strings.Contains(strings.ToLower(msg), "ssl") {
		return "TLS/SSL 握手失败，可能是代理或网络问题"
	}
	return msg
}

func sleepContext(ctx context.Context, d time.Duration) error {
	if d <= 0 {
		return nil
	}
	timer := time.NewTimer(d)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return ctx.Err()
	case <-timer.C:
		return nil
	}
}

// listIssues 分页拉取项目的 issue 原始 JSON。
// since 非零时只拉该时间之后有更新的 issue（GitLab 按 updated_after = updated_at 过滤，增量同步用）。
// 翻到 MaxPages 上限而最后一页仍是整页时，不静默截断：返回已拉到的数据 + *PaginationWarning。
func (c *Client) listIssues(ctx context.Context, project, state string, since time.Time) ([]json.RawMessage, error) {
	path := "/projects/" + project + "/issues"
	maxPages := c.maxPages()
	var all []json.RawMessage
	lastFull := false
	pages := 0
	for page := 1; page <= maxPages; page++ {
		params := url.Values{
			"state":      {state},
			"issue_type": {"issue"}, // 排除 task / incident / test_case，别把检查项当 issue 派工
			"scope":      {"all"},
			"order_by":   {"created_at"},
			"sort":       {"asc"},
			"per_page":   {strconv.Itoa(perPage)},
			"page":       {strconv.Itoa(page)},
		}
		if !since.IsZero() {
			params.Set("updated_after", since.UTC().Format(time.RFC3339))
		}
		body, err := c.get(ctx, path, params)
		if err != nil {
			return nil, err
		}
		var items []json.RawMessage
		if err := json.Unmarshal(body, &items); err != nil {
			return nil, &APIError{Kind: KindPayload, Message: "解析 issue 列表失败：" + err.Error()}
		}
		all = append(all, items...)
		pages = page
		lastFull = len(items) >= perPage
		if !lastFull {
			break
		}
	}
	if lastFull && pages == maxPages {
		return all, &PaginationWarning{Resource: "issue 列表", Project: displayProject(project), Pages: pages, PerPage: perPage}
	}
	return all, nil
}

// getIssue 拉取单张 issue 原始 JSON。
func (c *Client) getIssue(ctx context.Context, project, iid string) (json.RawMessage, error) {
	path := "/projects/" + project + "/issues/" + url.PathEscape(iid)
	body, err := c.get(ctx, path, nil)
	if err != nil {
		return nil, err
	}
	return json.RawMessage(body), nil
}

// listNotes 分页拉取单张 issue 的 note（评论）原始 JSON，按创建时间正序。
// 与 listIssues 一致：翻到上限而最后一页仍是整页时返回部分数据 + *PaginationWarning。
//
// 默认发 activity_filter=only_comments（GitLab 真实的服务端过滤参数，能少翻系统 note 页）；
// 老版本自建实例不认识该参数会返回 400，此时降级为不带该参数重试，而不是整体删除。
func (c *Client) listNotes(ctx context.Context, project, iid string) ([]json.RawMessage, error) {
	raws, err := c.listNotesPages(ctx, project, iid, true)
	if err != nil {
		var apiErr *APIError
		if asAPIError(err, &apiErr) && apiErr.Status == http.StatusBadRequest {
			return c.listNotesPages(ctx, project, iid, false)
		}
		return nil, err
	}
	return raws, nil
}

// listNotesPages 是 listNotes 的实际分页实现；withActivityFilter 控制是否带服务端过滤参数。
func (c *Client) listNotesPages(ctx context.Context, project, iid string, withActivityFilter bool) ([]json.RawMessage, error) {
	path := "/projects/" + project + "/issues/" + url.PathEscape(iid) + "/notes"
	maxPages := c.maxPages()
	var all []json.RawMessage
	lastFull := false
	pages := 0
	for page := 1; page <= maxPages; page++ {
		params := url.Values{
			"sort":     {"asc"},
			"order_by": {"created_at"},
			"per_page": {strconv.Itoa(perPage)},
			"page":     {strconv.Itoa(page)},
		}
		if withActivityFilter {
			params.Set("activity_filter", "only_comments")
		}
		body, err := c.get(ctx, path, params)
		if err != nil {
			return nil, err
		}
		var items []json.RawMessage
		if err := json.Unmarshal(body, &items); err != nil {
			return nil, &APIError{Kind: KindPayload, Message: "解析评论列表失败：" + err.Error()}
		}
		all = append(all, items...)
		pages = page
		lastFull = len(items) >= perPage
		if !lastFull {
			break
		}
	}
	if lastFull && pages == maxPages {
		return all, &PaginationWarning{Resource: "issue 评论", Project: displayProject(project), IID: iid, Pages: pages, PerPage: perPage}
	}
	return all, nil
}

// displayProject 把 URL 编码的项目路径还原成可读形式，用于告警文案。
func displayProject(project string) string {
	if u, err := url.PathUnescape(project); err == nil && u != "" {
		return u
	}
	return project
}
