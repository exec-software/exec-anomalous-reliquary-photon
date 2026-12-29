# 0021 · Review new-window links on the free desktop

Accepted for the Linux development build on 2026-12-28.

## Problem

Some sites send ordinary links to another window. Photon does not create
native popups, so these links can appear to do nothing. A fresh panel
lets the reader keep the original document and open the link alongside
it. A form submission or a script asking for a window needs different
semantics. Replaying a form address as a GET would lose the submission.

## Decision

Opt website views into the mounted WebKit link extension only in normal
browser mode. The provider cancels the native window and reports a
user-activated HTTP or HTTPS GET link. Keep the link separate from page
navigation, site messages and download decisions. Embedded controls and
explicit confirmation mode retain their existing contracts.

Present the destination in the trusted toolbar of the source panel.
Offer **Open in new panel** and dismissal. **Ctrl+Shift+O** accepts the
visible suggestion. **Escape** dismisses it. Bind the action to the
source and the displayed request. Discard stale decisions on navigation,
Home, source teardown and session replacement.

Start a fresh visit only after approval. Use the original workspace and
website profile. Reserve the panel before consuming the request. A full
desktop must leave the page and the suggestion available. Keep pending
links out of saved workspaces and recovery copies.

Use [NIL’s two optional browser commands](https://github.com/exec-software/exec-nilf/blob/08d7349d0a4d47c2295b1cfe5ff746521b660500/docs/design/NIL-0252-mounted-browser-links.md)
and the [matching WebView book and provider](https://github.com/exec-software/exec-nilf-webview/pull/10).
A single WebView revision selects the source import and its CMake
directory. This lets Djinn build the pair alongside an older checkout
without replacing local work or reusing its provider cache.

## Tradeoffs

Opening a link takes an extra decision. The new panel has its own page
history and no script connection to the source. This covers ordinary
links. Authentication popups, scripted windows and targeted forms can
require a real window relationship and remain outside this contract.

## Verification

Run the [decision checks](../../tests/links.ny) with Djinn, then the
[gesture](../../tests/panel_links.py) and [capacity](../../tests/panel_link_capacity.py)
tests. Use a private Xvfb display with a loopback fixture. Click a link that
requests a new window and verify the destination sees no request during
review or after dismissal. Approve the link, verify one visit and
interact with the original document. Exercise a source navigation,
an unsupported destination and a full desktop. Test both the strict VM
and native Linux and repeat on the extracted Debian package.
