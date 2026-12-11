# Adding a New `ui://museloop/<name>` View

Step-by-step procedure for extending museloop's MCP Apps surface with a new view resource.

## Prerequisites

- `MUSELOOP_MCP_APPS_ENABLED=true` set in your environment
- A built single-file HTML artifact for the view. This repository ships only
  prebuilt artifacts; it carries no frontend source tree and no bundler config,
  so the artifact comes from outside it.

## File Structure

A new view named `my-view` needs two things:

```
src/museloop/ext_apps/
└── apps.py                          # Register the ui://museloop/my-view resource

apps_static/
└── my-view.html                     # Built single-file artifact (inlined CSS/JS)
```

## Step-by-Step Procedure

### 1. Register the resource URI in `ext_apps/apps.py`

Add a constant for the new URI and map it to an artifact filename:

```python
MY_VIEW_RESOURCE_URI = "ui://museloop/my-view"

# Add to _RESOURCE_FILES dict:
_RESOURCE_FILES = {
    DASHBOARD_RESOURCE_URI: "dashboard.html",
    AGENT_RESOURCE_URI: "agent.html",
    EVENT_STREAM_RESOURCE_URI: "event-stream.html",
    MY_VIEW_RESOURCE_URI: "my-view.html",       # ← new
}

# Add to PREFERRED_FRAMES dict:
PREFERRED_FRAMES = {
    ...
    MY_VIEW_RESOURCE_URI: {"width": 800, "height": 600},  # ← new
}
```

### 2. Produce the single-file artifact

The view must arrive as **one** HTML file with CSS and JS inlined: the host
loads it into a sandboxed iframe under a strict CSP, so nothing else can be
fetched and `eval`/`new Function` are forbidden. Any bundler that inlines
everything works; the artifact's only requirement is a `#root` mount point and
a bridge call such as `callTool("render_my_view", {})` for its data.

### 3. Tag the rendering tool with `ui_meta(...)`

In `mcp_server/app_tools.py`, when registering the tool that renders this view's data, pass the resource URI:

```python
ok &= _register(
    render_my_view, "render_my_view", ["model", "app"], MY_VIEW_RESOURCE_URI, None
)
```

The `ui_meta(...)` call adds `_meta.ui.resourceUri`, `preferredFrameSize`, `prefersBorder`, `csp`, and `domain` automatically.

### 4. Verify

```bash
# The artifact resolves and the view renders
uv run museloop-mcp-server &
curl -s "ui://museloop/my-view" >/dev/null   # or the host's resource read
```

Grep the artifact for `eval(` and `new Function` before shipping — the host CSP
blocks both, and a bundle that uses either renders blank.

### 5. Test the HTTP-only boundary

Run the AST guard to confirm the new code doesn't import `clients.*`:

```bash
uv run pytest test/test_http_only_boundary.py -v
```

## Guardrails Checklist

Before merging a new view, verify:

- [ ] **Default-off**: view only registers when `MUSELOOP_MCP_APPS_ENABLED=true`
- [ ] **JIT-free**: no `eval` or `new Function` in the bundle (`npm run scan:jit`)
- [ ] **HTTP-only boundary**: `mcp_server/*` reaches state only via HTTP (`test_http_only_boundary.py`)
- [ ] **Bundle-size budget**: gzipped size within limits (`npm run check:size`)
- [ ] **Coverage ratchet**: test coverage hasn't dropped (`npm run coverage:ratchet`)
- [ ] **Single-file output**: `vite-plugin-singlefile` produces one HTML artifact
- [ ] **CSP-safe**: the structured `_meta.ui.csp` declares only loopback `connectDomains`

## Common Issues

- **View not appearing in host**: Ensure the resource is registered in `_RESOURCE_FILES` and the built artifact exists in `apps_static/`.
- **CSP violation at runtime**: Check that no external domains are used; only `http://127.0.0.1:9889` and `http://localhost:9889` are allowed in `connectDomains`.
- **Build fails with JIT token**: Look for third-party libraries that use `eval` internally; replace with JIT-free alternatives.
