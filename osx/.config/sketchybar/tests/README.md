# Codex usage

The bar polls live account usage every five minutes through `codex app-server`
(`account/rateLimits/read`). Percentages mean **remaining**, e.g. `97% wk`.
Colors warn at 30% remaining (yellow) and 10% remaining (red).
Clicking the item or waking the machine also requests an update.

Requires `codex`, `python3`, and `sketchybar` on PATH, and a ChatGPT login in
Codex. The app-server API is experimental; this integration was verified with
Codex CLI 0.154.0. No model session is started and no session logs are scanned.
Codex manages credentials; after a failed usage request, the plugin asks Codex
to refresh its token and retries once. A file lock prevents overlapping polls.

A failed request displays `stale` rather than a cached percentage. Requests
have a 25-second overall deadline plus up to two seconds for process cleanup.
If `stale` persists, check connectivity and run `codex login`, then click the
item. The CLI and usage page must be signed into the same account/workspace.

Run offline regression tests (mocked Codex and SketchyBar, no real credentials):

```sh
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s sketchybar/tests -v
```
