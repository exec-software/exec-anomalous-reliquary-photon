# 0026 · Fetch a loopback document in the Linux host

Accepted for Linux development on 2026-12-29.

## Problem

Photon can already process a local file in a restricted worker. The first
networked page needs an explicit origin, bounded waiting and cancellation.
Granting the renderer a socket would let a document choose where the
browser connects. Storing its address in a session would allow a future
restore to contact a different program listening on the same port.

## Decision

Add an opt-in native command, `photon loopback http://127.0.0.1:PORT/path`,
for a trusted local development server. Require a literal IPv4 loopback
address and an explicit port from 1024 to 65535. Pass the initial URL once
to the broker at startup. The UI gets only the validated origin. Neither
a page nor a UI command supplies a replacement URL to the broker.

A fetch belongs to a fresh document generation. On a supervisor thread,
issue a single GET at a time and follow at most four redirects within
the initial origin. Check each destination before contacting it. Bound
the whole exchange to five seconds and accept at most 64 KiB of UTF-8
HTML. Keep cookies, credentials, proxies, script permission and profile
storage out of this path. Only a complete accepted body may cross into
the existing restricted renderer. Use its checked paint protocol.

Resize reflows the current document without a request. Reload cancels
the old generation and starts again from the original URL. Home, panel
close, ordinary navigation and session replacement cancel pending work
and release the original URL. Stop keeps the URL available for explicit
Reload. Keep saved slots blank and profile recovery off in this window.

## Tradeoffs

The experiment covers one top-level HTTP document from a server the
developer controls. It excludes public sites, TLS, DNS, external assets
and script execution. A local server can still observe a GET. Reload
can contact a different process if the port was reused. Keep regular
browsing on WebKitGTK and the local file snapshot behavior unchanged.

## Verification

Run the standalone engine tests before fetching any browser dependencies.
Exercise real loopback fixtures in a temporary window on Xvfb. Check a
successful redirect and the painted pixels, a different port receiving
no request, a cancelled slow load and a fresh replacement. Confirm that
a saved session contains no target and that a worker still has the prior
limits. Repeat against an extracted package. Keep the ordinary browser,
local document panel and worker lifecycle checks in the acceptance run.

Run `./photon test-engine` for the bounded HTTP and broker tests, then
`python3 -B tests/loopback_panels.py` for the [workspace test](../../tests/loopback_panels.py).
Pass `--package DIR` for an extracted build. The [color demo](../../examples/loopback_demo.py)
shows when the host fetched a new document.
