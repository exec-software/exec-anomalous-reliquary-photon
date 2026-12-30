# Photon

Photon is a Linux-first web browser for [Anomalous](https://github.com/exec-software/exec-anomalous).
Each tab is a workspace. Open several pages as panels, drag them into
place and use the pencil to name the workspace. Switch tabs to work on
something else. Return to find the same live pages where you left them.

![Photon’s dark Lambda desktop on Linux](docs/photon.png)

**Pre-alpha · v1-rc.1.** The Linux app runs as a native executable and in
the NIL VM. The Anomalous guest port is still ahead. This development
build uses candidate APIs and is intended for testing.

Photon is written in Ny on the [NIL Framework](https://github.com/exec-software/exec-nilf).
It uses [Dimension](https://github.com/exec-software/exec-anomalous-dimension)
to declare a repeatable page card and mount separate controls for the
toolbar and websites. Live websites use WebKitGTK. The local start
page and toolbar follow [Lambda's design records in Antimatter](https://github.com/exec-software/exec-antimatter/tree/master/lambda/docs).
Photon starts dark.
The half-circle button switches Photon’s controls to light. Websites
choose their own colors.

## Photon page engine

Try the [independent engine](docs/engine.md) on a trusted local page.
Photon parses HTML, builds its own DOM, applies CSS and paints directly
on the NIL canvas. The optional JavaScript interpreter can read and
replace DOM text, [change classes](docs/engine.md#element-classes),
evaluate [conditions](docs/engine.md#conditional-scripts)
and [dispatch button clicks](docs/engine.md#click-propagation)
in a trusted panel. Scripts start disabled. On Linux the native commands
use a [restricted worker](docs/adr/0024-linux-page-worker.md) for document
processing. Live websites remain on WebKitGTK.

```sh
./photon panel --scripts examples/relay.html
./photon panel --scripts examples/prism.html
./photon panel --scripts examples/signal.html
./photon panel --scripts examples/emission.html
./photon preview --scripts examples/spectrum.html
./photon render --width 420 examples/spectrum.html > spectrum.svg
```

Relay opens in a temporary workspace. Choose **Transmit** to see the
click travel to the button and back. **Absorb** stops it at the button.
**Reset** works through a listener on the parent. Try it with **Tab**
and **Enter**.

![Relay showing capture, target and bubbling](docs/relay.png)

In [Prism](docs/engine.md#element-classes), choose **Below 550 nm** to pass
four of the seven bands. **Show all** appears while a filter is active.
Try the controls with **Tab** and **Enter**. Resize the panel to reflow
the spectrum without losing your selection. The other two panels explore
[signal routing](docs/engine.md#conditional-scripts) and
[pulse width](docs/engine.md#button-events).

**Ctrl+Alt+O**
adds a document with scripts off. **Ctrl+T** opens a regular browser panel
and **Ctrl+Shift+S** pairs them. **Ctrl+R** restarts the selected local
renderer from its in-memory copy. A saved session restores that slot as
a Start page. [How document panels work](docs/engine.md#workspace-panels).

To see Photon fetch a page from a [local development server](docs/engine.md#loopback-previews),
run `python3 examples/loopback_demo.py`. **Ctrl+R** requests a new color.
Select **Iris**, then try **Back** and **Forward**. Resize the panel to
redraw without a request. The dedicated `./photon loopback URL`
command accepts only trusted HTTP pages on `127.0.0.1` with an explicit
port. Scripts stay off in these previews.

Run `./photon test-engine` with the NIL SDK, Rust compiler and GNU binutils.
This Djinn target works without a WebView provider or the browser's web
dependencies. The VM is an unconfined reference for trusted tests.

## Run the Linux package

On x86-64 Linux, launch an installed copy from **Applications → Photon**
or run `photon`. For the portable package, extract the whole directory
and run `./photon` inside it. Both use the system GTK 4 and WebKitGTK
6.0 libraries. Neither needs the SDK at runtime. See
[Debian builds and updates](#debian-builds-and-updates) to install a local build.

| Command | Shortcut |
| --- | --- |
| Type an address or search | Ctrl+L |
| Bookmark the page or edit its bookmark | Ctrl+D |
| Find and open a bookmark | Ctrl+B |
| Review, save or cancel downloads | Ctrl+J |
| New panel or close the selected panel | Ctrl+T or Ctrl+W |
| Open the link shown in the toolbar in a new panel | Ctrl+Shift+O |
| Reopen the last closed web panel | Ctrl+Shift+T |
| Review recently closed panels | Ctrl+Shift+H |
| Next or previous panel in this workspace | Ctrl+F6 or Ctrl+Shift+F6 |
| New workspace or confirm closing a workspace | Ctrl+N or Ctrl+Shift+W |
| Select a workspace | Alt+1 through Alt+0 |
| Previous or next workspace | Shift+Alt+Left or Shift+Alt+Right |
| Move a focused workspace title left or right | Ctrl+Shift+Left or Ctrl+Shift+Right |
| Find or move a panel across workspaces | Ctrl+E |
| Reload or show the local start page | Ctrl+R or Ctrl+H |
| Stage one panel or compare the front two | Ctrl+Shift+F or Ctrl+Shift+S |
| Return to the free layout | Escape |
| Arrange all panels into tiles | Ctrl+Alt+G |
| Save all workspaces or open a session | Ctrl+S or Ctrl+O |
| Save selected workspaces | Ctrl+Alt+S |
| Manage session recovery | Ctrl+Alt+R |
| Choose or manage a website profile | Ctrl+Alt+P |
| Quit | Ctrl+Q |

Drag a panel’s title bar to move it, or its lower corners to resize it.
Click the minus sign to roll it up. The bottom strip brings covered
panels forward. Double-click a title bar to fill the desk temporarily.
Tiling changes the saved positions. Stage and side-by-side leave them intact.

**Ctrl+F6** follows the bottom strip from left to right and wraps around.
It unrolls the destination and sends typing to the selected page. Stage
follows you. A side-by-side pair keeps its sides until you leave the pair.

Drag a workspace title past another tab’s midpoint and release at the
highlighted edge. Hold near an end to scroll a long strip. **Escape**
cancels the drag. Moving a background tab keeps your current workspace
open. **Alt+1** through **Alt+0** and saved sessions follow the new order.
Double-click the active workspace title or use its pencil to rename it.

The address bar accepts HTTP and HTTPS. Bare domains use HTTPS. Type a
scheme for a single-label intranet host and use punycode for international
hostnames. Submitting search terms sends them to DuckDuckGo. The local
start page makes no search requests as you type.

## Finding a page

Click **Photon** or press **Ctrl+E**. Each diagram shows a workspace’s
free layout, including panels covered by other pages. Type part of the
workspace name or page address. The filter runs locally. Use **↑** and
**↓** to choose a result and **Enter** to bring that live panel forward.
Use **Move to…** to send a panel to an existing or new workspace.
**Escape** returns to your desktop.

![The workspace overview with three live layouts](docs/workspaces.png)

## Open a link in a new panel

**Ctrl+click** or **middle-click** a link to keep your place on the page.
Photon shows the destination in the toolbar. Choose **Open in new panel**
or press **Ctrl+Shift+O** to open it in the same workspace. **Escape**
dismisses the suggestion. Links that ask for a new window use the same
[review](docs/linux-package.md#open-a-link-in-a-new-panel).

![Photon showing a lunar calendar link above the original field guide](docs/panel-link.png)

## Recently closed

Press **Ctrl+Shift+T** to reopen a web page in its original workspace at
its previous size and position. Press **Ctrl+Shift+H** to choose an older
page. The diagram shows where the panel will open. Use **↑** or **↓** to
select a page and **Enter** to reopen it.

![Recently closed panels with a preview of the selected panel’s position](docs/recently-closed.png)

Photon remembers up to twelve closed pages in this window. Reopening
visits the address again. It cannot restore form edits or the page’s
Back history. See [Recently closed in the Linux guide](docs/linux-package.md#recently-closed)
for what clears the list.

## Downloads

Press **Ctrl+J** or click the download arrow to review files from any
workspace. Choose **Save as…** to pick a new destination. The original
request stays with its panel, even when it came from a form or a redirect.
Keep that panel open until the transfer finishes. See the
[Linux guide](docs/linux-package.md#downloads) for cancellation and file limits.

![Photon reviewing a request while another panel downloads a file](docs/downloads.png)

## Bookmarks

Press **Ctrl+D** on a page, check the address and give it a name.
Press **Ctrl+B** to filter your bookmarks by name or address. **Enter**
opens the result here. **Shift+Enter** opens it beside your work in a new
panel. The list and search stay on this computer.

![Photon’s bookmark list and selected address](docs/bookmarks.png)

A named profile keeps its bookmarks across launches. **Temporary** keeps
them only until you quit. Clearing site data preserves bookmarks. Removing
a profile deletes its bookmarks. See [Bookmarks in the Linux guide](docs/linux-package.md#bookmarks)
for keyboard controls and storage limits.

## Saving your work

Try [Optics.photon](examples/Optics.photon) with **Ctrl+O**. It opens
Wikipedia’s article on photons next to a start page. Two more workspaces
are ready for reading and projects. Review the address, select the
workspaces you want and choose **Add to session**.

To save part of your session, press **Ctrl+Alt+S** or choose **Save
workspaces…** in the Session menu or the workspace overview. Photon checks
the current workspace first. Review the addresses, select the workspaces
you want and choose **Save selected…**. The other workspaces stay open.
**Ctrl+S** still saves everything.

![Saving just Optics and Reading list](docs/save-workspaces.png)

The file uses the addresses shown when the review opened. If a page has
navigated since then, reopen the review to use its latest address. A
workspace with an unsupported address is unavailable until you change
or close that page. You can still save the others.

Photon writes a plain-text `.photon` file with up to ten workspaces and
twelve panels in total. It records names, current addresses, theme,
placement, stacking order, presentation and selection. URLs may contain
private information. Choose where to store the file accordingly.

Adding workspaces keeps your open pages and theme. Only the selected
workspaces make fresh visits to their saved addresses. To start over,
select all workspaces, choose **Replace session…** and confirm. That closes
the current pages and restores the complete file, including its theme.

The file contains no cookies, history, form contents, scroll positions or grants.
All workspaces in one window share its website profile.

In normal mode WebKit handles links, redirects and forms. Start with
`./photon --confirm` to review requested addresses. Approval in that mode
starts a fresh visit and cannot carry a form body.

## Website profiles

For everyday browsing, press **Ctrl+Alt+P** on the first start page.
Choose **New profile**, enter a name and select **Create and use**.
WebKit keeps that profile’s persistent cookies and site storage on this
computer. Sites decide when a sign-in expires. Session-only cookies still
expire when you quit.

![Photon offering Personal, Work and Temporary on a new launch](docs/website-profiles.png)

Launch Photon again to choose a profile. You can use different profiles
in separate windows. Only one running copy can use a given profile at a
time. **Temporary** forgets website data when the window closes. Choose
**Manage…** beside an inactive profile to clear website data or remove
the profile. Check the profile name before confirming.

Use `./photon --profile "Work"` to open an existing profile directly.
An address launch without a profile uses temporary site data. See the
[Linux guide](docs/linux-package.md#website-profiles) for storage locations,
privacy and launch options.

## Session recovery

Start Photon without an address and press **Ctrl+Alt+R**. Choose **Turn on**
to keep one local copy of your workspaces as you browse. Recovery starts
off for each profile. The copy includes page addresses in plain text.
Sign-in cookies stay in the website profile, separate from recovery.

On the next normal launch, review the layout and addresses before choosing
**Continue session**. Photon waits for your approval before contacting any
saved site. **Not now** leaves the copy untouched and pauses saving in this
window. You can review it again at the next normal launch.

![Reviewing the previous session with three workspaces before opening any sites](docs/session-recovery.png)

Press **Ctrl+Alt+R** and choose **Turn off and clear** to remove that copy.
For storage locations, interrupted saves and temporary launches, see
[Session recovery in the Linux guide](docs/linux-package.md#session-recovery).

## Build from source

[Djinn](https://github.com/exec-software/exec) builds and tests Photon.
The Git checkout includes the tool and its project driver. Use x86-64
Linux with Git, Bash, Python 3.9+, jq, pkg-config, a C++17 toolchain,
Rust 1.65+ with the standard library, GNU binutils,
CMake 3.21 or newer and development files for GTK 4 and WebKitGTK 6.0
(2.44 or newer). The SDK build also needs Python 3.12+,
Pandoc and LLVM development files. See the [NIL build guide](https://github.com/exec-software/exec-nilf/blob/dfe247bdf0af07c98c0f9a824b09b695aae8d98a/docs/getting-started/index.md).

From the Photon repository, run the following commands. If you already
have a compatible flat SDK, export its absolute path as `NIL_SDK` and skip
`./photon sdk`. An exported `NIL_SDK` takes precedence when building Photon.
The page engine uses [NIL dfe247b](docs/adr/0023-engine-sdk.md) for native
Unicode conversion and a silent preview. Refresh an older SDK before building.

```sh
sh setup.sh --name photon
./photon sdk
./photon deps
.execute/djinn.an check
.execute/djinn.an build
./photon
```

`sdk` checks out the [pinned NIL parent](scripts/dependencies.sh),
initializes its 21 source repositories at their recorded commits and
checks them against [the unit manifest](https://github.com/exec-software/exec-nilf/blob/dfe247bdf0af07c98c0f9a824b09b695aae8d98a/nilf.units.json).
It runs NIL’s Linux development SDK builder with LLVM and installs the
flat SDK at `.execute/djinn-runtime/nil-sdk/bin`. Each framework revision
gets its own source checkout under `.execute/djinn-void/deps/nilf-<revision>`.
The first run with an older managed SDK moves its existing publication
into the current layout.
Set `NIL_RUN_TESTS=ON` to run the framework’s CTest suite during setup.

`deps` fetches Dimension, NIL Web and NIL WebView separately and builds
the Linux provider. The [Djinn recipes](djinn.photon.nildata) stage imports
with Dimension and compile the native and VM targets with NIL. After setup,
building needs no Git network access. `./photon build` runs the same Djinn
build. Launching from source reuses a matching build.

For an existing checkout, run `./photon sdk` and `./photon deps` before
rebuilding. New-panel links need both the updated NIL runtime and the
[matching WebView source and provider](scripts/webview.rev). Earlier
runtimes can build Photon without supporting the link commands. Each
WebView revision now gets its own checkout and CMake build directory.
Older copies and any local edits stay in place.

If you supply a compatible flat SDK yourself, keep it in the real
`.execute/djinn-runtime/nil-sdk` directory or set `NIL_SDK` to its absolute
path. Djinn rejects a manual link at the runtime root.

```sh
./photon vm https://example.org/
./photon run --confirm https://example.org/
./photon package ../Photon-linux
```

The Linux package requires a new directory. Keep its launcher, libraries,
data files and notices together.

### Debian builds and updates

On amd64 Debian or Ubuntu, install `dpkg-dev` and `desktop-file-utils`
alongside the build tools above. From the checkout, choose a new file
for each build. The first command packages the portable Djinn build.
The second checks the package and launches it on a disposable Xvfb
desktop with `gtk-launch` from `libgtk-3-bin`.

```sh
./photon deb ../photon.deb
python3 -B tests/debian.py ../photon.deb --gui
python3 -B tests/install_user.py ../photon.deb
```

Choose **one** installation method. For per-user development, quit
Photon and run the following command from this checkout as your usual
user. Use only trusted builds. A package checksum detects damage and
does not identify the publisher.

```sh
./photon install-user ../photon.deb
```

Photon appears in Applications. The command is `~/.local/bin/photon`.
This registers Photon as a browser choice and leaves your default alone.
The installer checks system libraries and gives Photon its own dpkg
database under `~/.local/opt/anomalous-photon`. APT manages the system
libraries. It has no record of this per-user copy.

Use the same command with a newer build to update. Each successful update
prints a `./photon rollback-user` command with the exact retained directory.
Quit Photon before running it. The two builds switch places, including
their package databases. Bookmarks, profiles, downloads and recovery
files stay in place. Keep the directories you want to switch back to under
`~/.local/opt/.anomalous-photon.previous-*`. Each one costs a full copy.

For a system-wide install on a machine without a per-user copy,
use `sudo apt install ../photon.deb`. APT handles upgrades and removal
of the `anomalous-photon` package. Build on a compatible distribution.
Library package names and versions come from the build host.

A local package version such as `1.0~rc1+local20261228120000-1` identifies
a build of `v1-rc.1`. The timestamp is UTC, based on `SOURCE_DATE_EPOCH`
when supplied. Give successive builds increasing timestamps.

Both package formats [check the browser and provider](docs/adr/0019-portable-source-paths.md)
for paths into the build directories. The pinned compiler uses portable
source labels by default. If a check fails, make sure `NIL_SDK` points
to the new SDK or unset it to use the managed build. For a provider
failure, rebuild the WebView library without debug paths. A local source
launch can still use a development binary.

### Source archive

Run `.execute/djinn.an package` in Git to archive the selected, staged
sources under `.execute/djinn-void/packages/`. The archive omits the kit.
After extracting it, skip the checkout bootstrap and point `DJINN` to
the [matching external kit](https://github.com/exec-software/exec/tree/b1544f1ca078d34c90cca51ac9e07c5f2b9795e1).

```sh
export DJINN=/absolute/path/to/exec/.execute/djinn.an
./photon sdk
./photon deps
./photon build
./photon
```

## Verify a checkout

```sh
.execute/djinn.an inspect
.execute/djinn.an check
.execute/djinn.an audit --config djinn.photon.nildata
.execute/djinn.an test
./photon smoke
```

Djinn `check` validates the project and source selection. Djinn `test` runs
SDK upgrade checks, Reactor discovery and the application, navigation,
workspace, link decision and session suites. Both `./photon test` and the existing
`./photon check` invoke that recipe. `./photon smoke` adds the GUI in both
execution modes. It requires Xvfb, xauth, xdotool and xsel. The tests
use a private display and its isolated clipboard to verify address
selection. The test server listens only on loopback.

For release checks, test downloads, bookmarks, profiles, recovery after a
forced exit, panel cycling and reopening, new-panel links, tab order,
session replacement, selective import and full live panel capacity.
The full capacity test needs enough memory for 25 mounted WebViews.

```sh
python3 -B tests/document_panels.py
python3 -B tests/loopback_panels.py
python3 -B tests/loopback_links.py
python3 -B tests/event_panels.py
python3 -B tests/downloads.py
python3 -B tests/bookmarks.py
python3 -B tests/profiles.py
python3 -B tests/recovery.py
python3 -B tests/navigation.py
python3 -B tests/reopen.py
python3 -B tests/recent.py
python3 -B tests/panel_links.py
python3 -B tests/panel_link_capacity.py
python3 -B tests/sessions.py
python3 -B tests/combine.py
python3 -B tests/capacity.py
```

Pass `--package ../Photon-linux` to any of those Python tests or to
`tests/browser.py` to exercise a packaged launcher instead of the build.

[Release gates](docs/roadmap.md) · [Linux host](docs/adr/0006-linux-browser.md) ·
[Navigation](docs/adr/0007-engine-navigation.md) · [Workspaces](docs/adr/0008-free-desktop.md) ·
[Overview and imports](docs/adr/0009-workspace-overview.md) ·
[NIL source units](docs/adr/0010-nil-source-units.md) · [Djinn builds](docs/adr/0011-djinn-project-build.md) ·
[Selective saving](docs/adr/0012-save-workspaces.md) ·
[Workspace navigation](docs/adr/0013-workspace-navigation.md) ·
[Session recovery](docs/adr/0014-session-recovery.md) ·
[Website profiles](docs/adr/0015-website-profiles.md) · [Bookmarks](docs/adr/0016-website-bookmarks.md) ·
[Downloads](docs/adr/0017-approved-downloads.md) · [Debian packaging](docs/adr/0018-debian-desktop.md) ·
[Portable builds](docs/adr/0019-portable-source-paths.md) ·
[Recently closed](docs/adr/0020-reopen-panels.md) ·
[New-panel links](docs/adr/0021-panel-links.md) · [Page engine](docs/adr/0022-page-engine.md) ·
[Linux worker](docs/adr/0024-linux-page-worker.md) ·
[Document panels](docs/adr/0025-local-document-panels.md) ·
[Loopback previews](docs/adr/0026-loopback-engine.md) ·
[Engine links](docs/adr/0027-engine-links.md) · [Button events](docs/adr/0028-engine-events.md) ·
[Contributing](seed.md)

[MIT](license) · [Notices](notice.md) · [Contributors](contributors.md) ·
[Support Execute Software on Ko-fi](https://ko-fi.com/execsoftware)
