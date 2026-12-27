# 0007 · Let WebKit navigate the mounted page

Accepted for the Linux development build on 2026-12-27. This refines
[0006](0006-linux-browser.md) for hosts with browser mode.

## Problem

An embedded HTML control can report a requested address without telling its
host which frame requested it or what body went with it. Starting a new visit
for every notification can turn a form submission into a GET, move an iframe
into the main tab, or follow a redirect without an explicit decision.

A page can also have keyboard focus while text appears selected in another
WebView. Selecting an address in JavaScript alone leaves GTK sending key
events to the previous view.

## Decision

Stage the HTML and application modules through Dimension. Mount one trusted
toolbar and a separate control for each live web page. Enable NIL WebView's
browser mode on a page only after Ready and before its first load. The bar
stays in embedded mode. Only the bar and the native menu can issue Photon
commands. Page messages carry no authority.

Use Dimension to start each typed HTTP(S) visit and match its operation.
Let WebKit handle links, history, redirects, frames and form bodies. Poll
the control and the browser event stream separately. Display top-level URI
changes. Keep a typed destination separate from the last committed address
so a failed visit can be retried or left. When a new visit supersedes a slow
one, stop the load, drain the pending operation and reuse the same view.

Give the toolbar's mounted child GTK keyboard focus before selecting the
input. Side-by-side mode displays two live slots in a single row. The
selected tab owns the address bar. Closing a tab destroys its view and slot.

Keep `--confirm` as an opt-in embedded mode. Approving the displayed URL
starts one fresh visit. Keep polling a cancelled operation's control so
the request may arrive before or after the cancellation. Never reconstruct
a form submission in this mode.

## Tradeoffs

The default route depends on a matching SDK and Linux provider. WebKit
owns its own history and shares one ephemeral network session between
tabs. The explicit route keeps up to 100 entries per tab and cannot offer
the same site compatibility. The host limits a window to 12 tabs.

Search terms go to DuckDuckGo only on submission. Direct addresses use
HTTPS by default, with HTTP defaults for localhost, 127.0.0.1 and [::1].
These Linux choices grant no Anomalous rights.

## Verification

Run `./photon smoke` with the pinned dependencies. The test driver uses a
private X display and a loopback HTTP server. Check both execution routes
for redirect and subframe identity, a single POST with its original body,
typing a new address after a page has focus, interrupting a slow document
and returning to it with Back. In confirmation mode check that a page
message does nothing, the link waits for approval and history survives a
second tab. Open two loaded pages side by side, resize the window, switch
the active tab and close it. Launch a staged package outside the checkout.
