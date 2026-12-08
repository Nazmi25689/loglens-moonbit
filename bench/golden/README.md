# bench/golden — reference numbers

This directory holds reference outputs that our numbers are compared against.
Nothing here is produced by loglens itself except where explicitly marked.

## Rules

1. Never edit a golden file to make a test pass. If a golden is wrong, fix the
   generator and regenerate; if goaccess disagrees on purpose, record the reason
   in `docs/conformance.md` first.
2. Every golden records the exact tool version that produced it. A golden
   without a version is not usable.
3. Keep the corpus small enough to review: one file per log family, a few
   hundred lines each. Large inputs belong in a benchmark, not a golden.

## Layout (planned, W4)

```
bench/
  corpus/          # real-world shaped logs (Apache, Nginx, Caddy, Traefik)
  golden/          # <corpus>.json from goaccess + <corpus>.txt from the jq view
  jq/              # the jq mapping conformance.jq (goaccess JSON -> view format)
  README.md        # pinned goaccess version and how to regenerate
```

## Current state

Phase 0 ships no goaccess-derived golden yet. What exists today:

- the exact conformance view for the embedded `SAMPLE` fixture, asserted in
  `stats_wbtest.mbt` (a regression lock on our own output);
- a CI step that runs `--conformance` twice and diffs the two runs, so the view
  cannot become order-unstable.

W4 adds `bench/corpus/` and `bench/golden/*.txt`, generated as described in
`docs/conformance.md`, with the goaccess version pinned in `bench/README.md`.
