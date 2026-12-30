# Photon release gates

The Linux development build is v1-rc.1. Qualifying v1 requires separate
evidence for the host, the browsing experience and the guest.

## Photon page engine

[The local engine](engine.md) builds a DOM, optionally evaluates inline
JavaScript, resolves styles and produces a display list. [ADR 0022](adr/0022-page-engine.md)
keeps this path independent of live browsing. Test [headless output](../tests/engine.py)
and [native canvas reflow](../tests/engine_preview.py) on both execution routes.

The [native Linux worker](adr/0024-linux-page-worker.md) receives local
document bytes, enforces resource limits and sends checked drawing commands.
[Worker lifecycle tests](../tests/engine_worker.py) cover a forced exit and
a stalled resize. The standalone preview exits and can be opened again.

[Local document panels](adr/0025-local-document-panels.md) now use those
workers inside the temporary Linux workspace. [The paired-panel test](../tests/document_panels.py)
checks that a live page keeps responding through a sibling renderer's
exit, timeout and restart. Local slots reopen as Start pages.

The [host-owned loopback loader](adr/0026-loopback-engine.md) now handles
a trusted HTTP document from one explicit local origin. The [panel
test](../tests/loopback_panels.py) checks redirects, cancellation, saved
sessions and resize. The [demo](engine.md#loopback-previews) makes each
new response visible. This route always leaves scripts off.

[Native links and history](adr/0027-engine-links.md) use the same
origin after redirects. [Live checks](../tests/loopback_links.py) cover
mouse and keyboard input, reflow, history branching and cancellation.
The [HTTP client](../code/linux/loopback.rs) runs over a single exchange
supplied by Linux or an offline fixture.

[Button events](adr/0028-engine-events.md) in trusted local panels now
retain script bindings across clicks and reflow. The [broker test](../tests/event_broker.py)
checks one-use activation during resize and failed dispatch. The
[live counter](../tests/event_panels.py) checks mouse and keyboard input,
script opt-in and restart. Network pages still run without scripts.

[JavaScript conditions](adr/0029-engine-conditions.md) select a branch
and preserve block bindings captured by listeners. The [optical switch](engine.md#conditional-scripts)
exercises this in a live panel. The [optional reference test](../tests/engine_reference.py)
compares the supported subset with Node.js on local fixtures.

[Element classes](adr/0030-engine-classes.md) now connect DOM updates
to CSS and keyboard navigation. [Prism](engine.md#element-classes)
hides and restores a button while preserving its listener. The
[WebKitGTK comparison](../tests/class_reference.py) checks class order,
raw spacing and return values on local fixtures.

[Click propagation](adr/0031-engine-propagation.md) lets a parent
handle multiple buttons. [Relay](engine.md#click-propagation) shows
the path for a mouse or keyboard activation. Compare [ordered traces
with WebKitGTK](../tests/propagation_reference.py) and test [the live
controls](../tests/relay_panels.py) after a resize and restart.

Before connecting a public website to the engine, qualify these boundaries.

1. Bind one guest request to an address grant when Anomalous exposes an
   application-facing stream or HTTP service. Test cancellation on
   revocation, redirects requiring fresh approval and teardown on the
   target. Keep DNS, verified HTTPS and public access separate.
2. Add HTML recovery and DOM mutation cases, parser timing, JavaScript
   functions, more event types, text shaping and accessibility. Track
   compatibility against selected Web Platform Tests and Test262 cases.
3. Exercise Dimension’s [proposed guest page surface](https://github.com/exec-software/exec-anomalous-dimension/blob/69f9f1b515da1268f9c61de4eddffa356ae22d78/docs/roadmap.md#guest-page-surface)
   when the app kit publishes it. The proposal covers checked drawing,
   scale and scroll, focus and one-use activation on a presented revision.
   Test overlapping panels, cancelled gestures and teardown on the guest.
   Keep the trusted Linux controls available during qualification.

[The engine SDK update](adr/0023-engine-sdk.md) moves UTF-8 encoding
into NIL. The Linux canvas now opens silently. Keep both execution routes
and the packaged preview in the rendering checks.

## Everyday use on Linux

Use Photon on Linux to test Anomalous interactions through Dimension and
Lambda during development. Keep the workspace model and the trusted user
decisions shared. Linux owns the GTK host, WebKit renderer and local paths.
[Session recovery](adr/0014-session-recovery.md) now uses Dimension’s
[portable settings](https://github.com/exec-software/exec-anomalous-dimension/blob/e0e1b4615d3d5f5967be6b688f312a07b36fa697/code/anomalous.settings/readme.md)
for the preference and writer lock. The [restart test](../tests/recovery.py)
checks both normal quit and forced termination, including review before
visiting any saved address.

[Website profiles](adr/0015-website-profiles.md) use the shared
[Dimension profile control](https://github.com/exec-software/exec-anomalous-dimension/blob/bb1a2f8d15c9bbda7a505a8f590de4335dbd1c49/code/anomalous.html.profile/readme.md)
and [NIL WebView profile mount](https://github.com/exec-software/exec-nilf-webview/pull/8).
The [Linux profile test](../tests/profiles.py) checks WebKit cookies,
local storage, separate recovery copies and the two cleanup decisions.
The [NIL runtime](https://github.com/exec-software/exec-nilf/blob/9deb08819a5c110c0a2e342130a7b4b9ae28e3d5/docs/design/NIL-0228-linux-website-profiles.md)
supplies an explicit mount for websites. The toolbar and panel frames
keep using ephemeral views.

[Bookmarks](adr/0016-website-bookmarks.md) follow the active profile.
The [bookmark checks](../tests/bookmarks.py) exercise local filtering,
selection, a site changing its address during review, temporary browsing,
relaunch and profile cleanup. The [capacity test](../tests/capacity.py)
checks opening beside a live panel on a full desktop.

[Downloads](adr/0017-approved-downloads.md) use the
[NIL host commands](https://github.com/exec-software/exec-nilf/blob/9deb08819a5c110c0a2e342130a7b4b9ae28e3d5/docs/design/NIL-0239-webview-download-approval.md)
and the [opt-in WebView provider](https://github.com/exec-software/exec-nilf-webview/pull/9).
The [Linux test](../tests/downloads.py) exercises the real chooser,
original POST, cancellation, cleanup on panel close and continued use of
the source document. Keep checking the provider and SDK together. A
second simultaneous download needs a different panel.

The [Debian desktop package](adr/0018-debian-desktop.md) uses the same
Djinn build as the portable directory. Test the [menu launch](../tests/debian.py)
and [per-user upgrade and rollback](../tests/install_user.py) in a disposable
home before replacing a daily installation. The [portable build check](adr/0019-portable-source-paths.md)
uses [NIL’s source labels](https://github.com/exec-software/exec-nilf/blob/9deb08819a5c110c0a2e342130a7b4b9ae28e3d5/docs/design/NIL-0244-portable-application-builds.md).
The Linux package step checks the browser, engine and provider for known build roots.
Exercise it in a normal home directory when either dependency changes.

[Recently closed](adr/0020-reopen-panels.md) keeps up to twelve web
addresses and free positions in memory for this window. The
[reopen checks](../tests/reopen.py) verify placement, live neighboring
pages and a fresh visit after a form submission. The [review checks](../tests/recent.py)
cover selection, removal, clearing and workspace closure. Test [session
boundaries](../tests/sessions.py) and [retry at capacity](../tests/capacity.py)
alongside both keyboard shortcuts.

[New-window links](adr/0021-panel-links.md) use the
[NIL browser commands](https://github.com/exec-software/exec-nilf/blob/08d7349d0a4d47c2295b1cfe5ff746521b660500/docs/design/NIL-0252-mounted-browser-links.md)
and [WebView’s opt-in link support](https://github.com/exec-software/exec-nilf-webview/pull/10).
[Real link gestures](../tests/panel_links.py) exercise toolbar review,
dismissal, source navigation and opening a separate panel. Check
[retry at the panel limit](../tests/panel_link_capacity.py) whenever
changing the desktop or its WebView allocation.

## Linux development build

- A Ny session owns the dark-by-default Lambda desktop. Its workspace
  tabs hold live, overlapping panels. Save and Open preserve portable
  layouts and addresses. See [the workspace decision](adr/0008-free-desktop.md).
  The [workspace overview](adr/0009-workspace-overview.md) finds live
  pages by workspace or address. Add selected saved workspaces to the
  running session or explicitly confirm a full replacement.
  [Save selected workspaces](adr/0012-save-workspaces.md) to create a
  portable session without closing or reloading the other pages.
  [Workspace navigation](adr/0013-workspace-navigation.md) follows a stable
  panel strip, transfers keyboard focus and keeps reordered tabs in saved
  sessions. The [live checks](../tests/navigation.py) use three independent
  WebKit inputs and the GTK file chooser.
- [Djinn](adr/0011-djinn-project-build.md) checks the project, builds both
  native and NIL VM executables and runs the test recipe. Its source package
  uses the Git index. The Linux package bundles the native target and provider.
- [NIL Framework #104](https://github.com/exec-software/exec-nilf/pull/104)
  split the source tree into 21 pinned units. Photon’s optional
  [SDK setup](adr/0010-nil-source-units.md) mounts the recorded commits
  before running the upstream builder. Web and WebView remain independent.
  The [dependency script](../scripts/dependencies.sh) pins the three
  repositories and Dimension’s SDK branch by commit.
- Dimension stages the HTML, desk, settings and application modules, matches explicit
  navigation operations and discovers the repeatable page in Reactor.
  See [Dimension's web navigation decision](https://github.com/exec-software/exec-anomalous-dimension/blob/32bcf11d15bbea85a01c233796e8d7ec8d07c541/docs/adr/0010-explicit-web-navigation.md).
  The [desk strip](https://github.com/exec-software/exec-anomalous-dimension/blob/32bcf11d15bbea85a01c233796e8d7ec8d07c541/docs/adr/0012-desk-removal-and-free-placement.md)
  supplies workspace identities, names, selection and removal. Dimension’s
  [move_desk](https://github.com/exec-software/exec-anomalous-dimension/blob/e0e1b4615d3d5f5967be6b688f312a07b36fa697/docs/adr/0018-desk-reordering.md)
  moves a tab by identity without changing the active workspace. Photon
  checks the original generation and session epoch before committing a drop.
- [NIL Framework #98](https://github.com/exec-software/exec-nilf/pull/98) and
  [NIL WebView #5](https://github.com/exec-software/exec-nilf-webview/pull/5)
  merged opt-in Linux browser navigation. Photon needs engine-owned
  form submissions, frame handling, history, top-level URL notifications
  and keyboard focus transfer between mounted controls. NIL free areas
  place, resize and raise the groups of live GTK children. A full session
  uses 25 of the 32 WebViews shared by the runtime and provider. Verify each new
  SDK and provider combination against the live panel tests.
- The [browser checks](../tests/browser.py) exercise real input on both
  execution routes using a loopback fixture. The [package guide](linux-package.md)
  covers the separately launchable native directory.

## Open gates

1. **Linux qualification.** Repeat the suite on the released SDK and
   provider. Verify Wayland and X11, keyboard navigation, screen reader
   behavior, scaled displays, long sessions and process recovery.
2. **Browsing policy.** Define site permissions, scripted windows, download resumption,
   per-site data controls and certificate reporting. Check storage and
   profile isolation over longer sessions on the release kit.
   Review the browser boundary before recommending use with sensitive data.
3. **Anomalous host.** Supply a guest web renderer, route search and address
   entry through the UNIBAR and bind each visit to an address-scoped
   navigation grant. Obtain a host file grant for each download. Keep the shipped one-card stack. Place instances of
   `org.anomalous.photon.page` on a personal Lambda field using
   `place.org.anomalous.photon.page`. Exercise refusal, revocation and
   teardown on the target.
4. **OS integration.** Pin a verified component revision at
   `reliquary/photon`, update the consuming build and demonstrate the
   installed artifact in Anomalous.
