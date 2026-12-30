# Working on Photon

Start with [the Linux host](docs/adr/0006-linux-browser.md),
[engine navigation](docs/adr/0007-engine-navigation.md),
[free workspaces](docs/adr/0008-free-desktop.md),
[workspace overview and imports](docs/adr/0009-workspace-overview.md) and the
[release gates](docs/roadmap.md). The shared Execute rules are in
[docs/agents.md](docs/agents.md). Audit with `djinn.photon.nildata`.
The starter also carries a manifest for its bundled tools.

[Djinn owns the build](docs/adr/0011-djinn-project-build.md). Run
`.execute/djinn.an check`, `build` and `test` separately. Change the
project recipes when Photon needs different compiler arguments. Keep
the shipped Djinn bundle and its providers at the same upstream revision.
A directory link at the runtime root breaks the source check. Run
`./photon sdk` to move an old managed publication inside `nil-sdk/`.
Use `NIL_SDK` for an external installation.

For [the page engine](docs/engine.md), run `./photon test-engine` from
a clean checkout before fetching WebView. Keep the engine project free
of website and toolbar imports. A cached browser build can hide missing
dependencies. Verify native canvas pixels as well as SVG geometry. A
comment or font change inside a word must not create a line break.
Retain original script sources before evaluation, and discard the entire
private DOM if a later program fails. Keep HTML replacement rules in the
tokenizer before calling NIL's scalar converter. [Compare canvas audio
events](docs/adr/0023-engine-sdk.md) when changing SDKs. A quiet machine
can hide an unwanted attempt to open the audio device.

The native [Linux worker](docs/adr/0024-linux-page-worker.md) must confirm
its restrictions before receiving input. Keep the strict VM test route
on trusted fixtures. Reserve the three standard descriptors before making
the broker socket pair. A desktop launcher can close all three, which
once let stdout replace the peer socket and hang the first render.
Run `tests/engine_worker.py` against both the checkout and extracted build.

For [workspace panels](docs/adr/0025-local-document-panels.md), keep
renderer generations independent of reusable panel IDs. A crash can
arrive after a resize. A terminal error still retires the worker, while
a frame for an old width must be ignored. Never infer a file or a script
permission from a session address. Use `tests/document_panels.py` on the
native build and its extracted package. Check a live counter alongside
a stopped renderer to detect event loop stalls.

For [loopback previews](docs/adr/0026-loopback-engine.md), keep the
history in the broker. Only a user gesture can select a checked link.
Resolve against the final response URL and replay the requested one on
Reload or history traversal. A folded panel has no viewport and never
requests its new generation until revealed. Test Back while folded in
`tests/loopback_links.py`. Keep the wall clock budget across redirects and partial
reads. A pending fetch must close promptly on Reload or Home. Home also
releases all entries. Check both with
`tests/loopback_panels.py`. A listening second port catches a wrong
connection even when the server never sees a complete HTTP request.

For [button events](docs/adr/0028-engine-events.md), a pending resize
can arrive before the worker consumes a click. Preserve the approved
click against its original width, then reflow the changed DOM. Only the
newest layout can publish a target. `tests/event_broker.py` sends each
press twice alongside two resizes. `tests/event_panels.py` checks the
actual painted digits against a reference strip on the same display.
Move the pointer off the button before sampling to avoid its hover tint.

For [conditional scripts](docs/adr/0029-engine-conditions.md), check for
errors in both arms before evaluating either. Keep references to binding
cells across block exits. Copying only the current value loses mutations
shared by sibling callbacks. Exercise the selected output while muted
in `tests/condition_panels.py`. A frame can show the new beam while a
button still has its hover tint. Wait for both colors before measuring.

For [element classes](docs/adr/0030-engine-classes.md), compare
`className` inside the program before painting. Layout can collapse
whitespace that distinguishes a forced toggle from a list rewrite.
`tests/class_reference.py` checks both with WebKitGTK. After a control
hides itself, try the old press again and try its former index on the
new revision. Neither should invoke the listener.

For [click propagation](docs/adr/0031-engine-propagation.md), check
both visits at the button. They share phase 2, but a stop during
capture skips the second visit. A callback that removes a whole group
can still reach its ancestors on the original path. Exercise the
48-level case with many buttons. Repeating an ancestor and listener
search for every button on every frame used a large share of the
worker CPU allowance. Index paths once and recheck visibility and
attachment on each use.

When a nested block shadows the event parameter, apply the local
binding rules from the opening brace. A skipped operand may mention
that local before the declaration. Reading it on a live path must
fail until initialization. Include both cases when changing validation.

The [Debian build](docs/adr/0018-debian-desktop.md) uses the same package
directory. Keep the system launcher link relative so staged installations
can run in a private root. Check the incoming application thoroughly.
Requiring a working outgoing executable or its old system libraries can
block rollback when it is most needed. Exercise an interrupted first
install after desktop registration and a rollback from a damaged build.
[Check portable builds](docs/adr/0019-portable-source-paths.md) from a
normal home directory. The old SDK emitted source paths even without
debug information. The current SDK uses basename and line by default.
Check physical paths as well as links. A WebView checkout has separate
`src` and `native` directories. Checking only the Matrix imports misses
paths compiled into the C++ provider.

For toolchain changes, start with [NIL source units](docs/adr/0010-nil-source-units.md).
An empty source directory can be an uninitialized submodule. Use the
parent’s recorded commits. Building from the latest branch of each unit
can silently mix revisions. Check a fresh clone as well as a cached build.
Keep Dimension on an SDK revision with `move_desk`, `remove_desk` and the explicit
HTML APIs. Importing both `nil.std.io` and `nil.std.text` makes an
unqualified `ends_with` ambiguous on this SDK. Keep the session dispatcher
free of file I/O imports.

Keep these boundaries intact when changing navigation.

- [New-panel links](docs/adr/0021-panel-links.md) need both runtime
  commands and the provider from `scripts/webview.rev`. Check them with
  a real link gesture. A successful build with an earlier runtime can
  still leave link review unavailable. Drain source navigation before
  acting on the serial from the trusted toolbar. A changed viewport
  means the host made room for a prompt. Wait for the toolbar paint
  before accepting a shortcut.

- A committed page can still have a pending Dimension operation. Stop and
  drain it before loading a new typed address. Remounting loses history.
- WebKit can turn a navigation into an attachment. An explicit operation
  reports cancellation while the browser stream finishes on the retained
  page. A download link can have no matching operation. Test both and
  verify the DOM still responds without replaying a request. Drain transfer
  events before closing a view. Another panel can pump WebKit and finish
  publishing an approved file before its source gets polled again.
- Back can restore a stopped document with a commit followed by a cancelled
  load. Probe a real interaction before deciding that the page is unusable.
- The embedded provider can report a requested URL and a cancelled operation
  in either order. Keep the control alive to collect both notifications.
- GTK routes keystrokes to a view. DOM focus chooses an input inside that
  view. Test Ctrl+L after filling in a website form.
- GTK can process Escape before WebKit finishes delivering typed characters.
  Keep focus on the trusted control when dismissing a bookmark name or
  filter. Test by typing into the editor and immediately pressing Escape
  with a focused website input underneath. Also test a refused shortcut.
- Raising an overlapping WebView leaves the old page focused. Transfer
  focus after placement when [cycling panels](docs/adr/0013-workspace-navigation.md).
  Keep the bottom strip in ID order. Reassigning IDs in stacking order on
  import would change the next keyboard destination.
- [Recently closed](docs/adr/0020-reopen-panels.md) needs the old panel
  stack after a successful drop and the committed address before pruning
  the view. Keep that list outside saved and recovery sessions. A full
  replacement can reuse workspace IDs. Clear the list on replacement
  and keep it on import. Check both an overview drop and a keyboard close.
- A captured title can receive a click even after a vertical drag out of
  the tab strip. Register the gesture on press so GTK can consume Escape
  before WebKit delivers any movement. Suppress the click after a drag
  and check the original strip generation and session
  epoch before moving a tab. Test a background drag with a different
  workspace selected.
- Only the trusted field and frame controls issue commands. Validate
  the originating handle, epoch and selection. Hidden pages stay mounted.
  Keep drag previews out of the saved geometry and out of Stage.
- Validate every session file before preview. Bind the selection to its
  checked order. Adding requires new IDs even for an identical file. Keep
  old views mounted and open only selected addresses after confirmation.
  Replacement has its own confirmation. Suppress global close and reload
  shortcuts while the target page is hidden behind the overview.
  Never restore permissions, request bodies or provider handles from a file.
- [Selective saving](docs/adr/0012-save-workspaces.md) uses a detached review.
  A background history change must never change an address after review.
  Bind the mask to the visible strip and revalidate the final selection.
  A window resize changes placement while keeping that same file review.
- [Session recovery](docs/adr/0014-session-recovery.md) needs the dirty
  flag before refresh. A page can change its URL without advancing the
  workspace epoch. Paint acknowledgements also set the flag, so coalesce
  changes and compare saved bytes. Check Dimension settings and the
  companion file before skipping an identical write. Ctrl+Q can exit
  before another tick. Flush before closing the views. Isolate
  `XDG_STATE_HOME` as well as `HOME` in every browser test.
- WebKit chooses a network session when mounting a view. Use the
  [profile mount](docs/adr/0015-website-profiles.md) only for sites.
  Hold the active file lock through WebView teardown and the management
  lock through both review screens. Reopening by name after confirmation
  could target a different profile. Exercise two names on the same origin,
  including a session-only cookie and a fresh process. Keep profile and
  recovery roots distinct even when the XDG directories coincide.
- A loaded panel needs two WebViews. The old 16-view limit could stop an
  eighth page loading. Exercise all twelve pages and slot reuse against the
  actual paired SDK and provider before changing either revision.
- The application declaration and Reactor discovery exercise the host
  contract. Only a working guest and an installed component close the
  Anomalous integration gate.
