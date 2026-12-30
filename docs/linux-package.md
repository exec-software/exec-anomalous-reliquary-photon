# Photon for Linux

This is a pre-alpha x86-64 build of the [Photon web browser](https://github.com/exec-software/exec-anomalous-reliquary-photon).
It uses the system GTK 4 and WebKitGTK 6.0 libraries. For an installed
copy, choose **Photon** in Applications or run `photon`. For the portable
build, keep the extracted directory together and run `./photon` there.
Use `photon` in place of `./photon` in this guide for an installed copy.

Close Photon before changing builds. A per-user update prints a command
for switching back. That command restores the browser program and leaves
all your data in place. See the
[installation and update guide](https://github.com/exec-software/exec-anomalous-reliquary-photon#debian-builds-and-updates).

Photon opens on a dark desktop. The half-circle button switches to light.
Use **Ctrl+L** to enter an address or search. Searches go to DuckDuckGo.

- **Ctrl+J** reviews [downloads](#downloads) across all workspaces.
- **Ctrl+D** saves or edits a [bookmark](#bookmarks). **Ctrl+B** opens your list.
- **Ctrl+T** opens a panel. Drag its title to move it and a lower corner
  to resize it. Click a panel in the bottom strip to bring it forward.
  **Ctrl+F6** and **Ctrl+Shift+F6** follow that strip forward and back,
  unrolling the destination and moving keyboard focus with you.
  **Ctrl+W** closes the selected panel. **Ctrl+Shift+T** reopens the last
  closed web page. **Ctrl+Shift+H** shows [Recently closed](#recently-closed).
- **Ctrl+N** creates a workspace. Use its pencil to rename it. Switch with
  **Alt+1** through **Alt+0**. **Ctrl+Shift+W** asks before closing a workspace.
- Drag a workspace title to the highlighted edge of another tab. **Escape**
  cancels a drag. With a title focused, **Ctrl+Shift+Left** and
  **Ctrl+Shift+Right** move it one place. Number shortcuts and saved
  sessions follow the new order.
- **Ctrl+E** shows every workspace. Filter by name or address, use the
  arrow keys and press **Enter** to jump to a live page. **Move to…**
  sends a panel to another workspace or a new one. **Escape** goes back.
- Double-click a panel title to fill the desk. **Ctrl+Shift+S** puts the
  front two panels side by side. **Escape** restores their positions.
  **Ctrl+Alt+G** replaces the layout with tiles.
- **Ctrl+S** saves the whole session. **Ctrl+Alt+S** opens **Save workspaces…**
  with the current workspace checked. Review the addresses, check the
  workspaces you want and choose **Save selected…**. The file includes names,
  theme, layout and addresses in plain text. URLs can contain private information.
- **Ctrl+O** shows every saved
  address. Select workspaces and choose **Add to session** to open those
  addresses alongside your live pages. **Replace session…** asks before
  closing all open pages and restoring the entire file and its theme.
  Cookies, form data and history stay out of the file.
- **Ctrl+Alt+R** manages [session recovery](#session-recovery).
- **Ctrl+Alt+P** opens [website profiles](#website-profiles).
- **Ctrl+R** reloads the page. **Ctrl+H** goes Home. **Ctrl+Q** quits.

Try the included `Optics.photon` with **Ctrl+O**. It opens a Wikipedia
article next to a start page with two more workspaces ready to use.
Review the address before accepting.

Pass one address on the command line, for example `./photon https://example.org/`.
The optional `--confirm` mode asks before opening a link or redirected address
as a fresh visit. Use normal mode for sites that submit forms.

Up to twelve panels across ten workspaces share one WebKit session.
Use this development build for testing.

## Preview a local file with the Photon engine

Use only trusted local HTML. The experimental engine runs its document
worker under Linux syscall and resource limits. It needs x86-64 Linux
with seccomp filtering, `close_range` (Linux 5.9+) and `/proc/self/exe`.
If worker setup fails, standalone commands exit with an error and a
workspace panel shows a recovery message. Live sites use WebKitGTK.
From an installed package, try the sample with and without inline scripts.

```sh
photon panel --scripts /usr/lib/anomalous-photon/relay.html
photon panel --scripts /usr/lib/anomalous-photon/prism.html
photon panel --scripts /usr/lib/anomalous-photon/signal.html
photon panel --scripts /usr/lib/anomalous-photon/emission.html
photon panel --scripts /usr/lib/anomalous-photon/spectrum.html
photon preview /usr/lib/anomalous-photon/spectrum.html
photon preview --scripts /usr/lib/anomalous-photon/spectrum.html
photon render --width 420 /usr/lib/anomalous-photon/spectrum.html > spectrum.svg
```

In the portable directory run `./photon panel --scripts relay.html`.
**Transmit** lights up all three phases of a click. **Absorb** stops
the click at the button, leaving the last row dark. Only the parent
handles **Reset**. Use **Tab** and **Enter** to try it with the keyboard.
Omit `--scripts` to see the same document offline with inactive controls.

For the spectrum filters, run `./photon panel --scripts prism.html`.
Choose **Below 550 nm**, then **Above 550 nm**. The first filter
passes four bands, the second passes three. Press **Tab** to reach
**Show all** and **Enter** to reset. The button disappears when the
full spectrum returns.

For the optical switch, run `./photon panel --scripts signal.html`.
Choose **Mute signal**, **Switch path**, then **Restore signal**. Both
tracks stay dark until you restore the signal. The recorder then lights
up. Press **Ctrl+R** to start again on the detector.

For the pulse demo, try `./photon panel --scripts emission.html`.
Use the pulse-width buttons or press **Tab** and **Enter**. A click
updates the DOM, the duty cycle and the length of the bar. Resize the
panel to check that the setting persists. Restart to return to 4 ms.
Only the initial trusted document gets the script permission.

The new window starts a temporary workspace. **Ctrl+Alt+O** opens another
trusted file with scripts off. **Ctrl+R** restarts the selected local
renderer from memory. To refresh the file from disk, open it again.
**Home** discards the copy. Saving a session keeps the panel's position
and restores a Start page there.

For the standalone commands use `./photon` and `spectrum.html`. The preview
uses X11 and EGL. Resize to reflow, scroll with the wheel or Page Down
and press Escape to close. Rendering to SVG requires no display.
Scripts default to off. The [engine guide](https://github.com/exec-software/exec-anomalous-reliquary-photon/blob/main/docs/engine.md)
lists the supported HTML, CSS and JavaScript subsets and limits.

## Preview a page from a local server

To try the included color demo, run `python3 loopback_demo.py` from the
portable directory. With the Debian package installed system-wide, run
`python3 /usr/lib/anomalous-photon/loopback_demo.py`. The demo starts
a loopback server on this computer. Press **Ctrl+R** for a new color.
Click **Iris**, then use **Back** and **Forward**. The response number
changes on each visit and stays the same when you resize the panel.
Close the window to stop the demo.

To try your own trusted server, use its port and path with
`./photon loopback 'http://127.0.0.1:8080/index.html'`. Use the literal
address and a port from 1024 to 65535. This command loads up to 64 KiB
of UTF-8 HTML, with scripts off. It follows up to four redirects within
the same origin. It makes no external asset requests. Click an underlined
link or use **Tab** and **Enter**. The panel keeps up to 32 visits in
memory. **Reload** retries the current address. **Home** discards the
preview and its history. Saved layouts
restore a Start page. Use regular browsing for public websites.

## Open a link in a new panel

In normal browsing, **Ctrl+click** or **middle-click** an HTTP or HTTPS
link. A link that asks for another window also works with an ordinary
click. Check the destination above the page. Scroll a long address
horizontally to read it in full.

- Choose **Open in new panel** or press **Ctrl+Shift+O**. The new panel
  uses the same workspace and website profile. The original page stays
  open. Press **Ctrl+Shift+S** to place the two panels side by side.
- Choose **Dismiss** or press **Escape** to leave the link unopened.
  Navigating away from the source clears the suggestion.
- If all twelve panels are in use, close a different panel, return to
  the original page and try the suggestion again.

Photon waits for your decision before visiting the link. Saved sessions
and recovery copies omit pending suggestions. Scripted popups and forms
targeting another window are unsupported. The separate `--confirm` mode
continues to review addresses in the current panel.

## Recently closed

Open **Panel → Recently closed…** or press **Ctrl+Shift+H**. Select a
page to see its address and workspace. The highlighted rectangle shows
where the panel will return. Reviewing the list makes no web requests.
Press **Enter** or double-click a row to reopen it. **Delete** removes a
row. **Clear list** removes all of them. **Escape** returns to your desk.

**Ctrl+Shift+T** reopens the newest entry directly. If twelve panels are
already open, close a start page or another panel to make room. The entry
remains available in **Recently closed**. If you closed another web page,
that page is now first.

Photon remembers the last twelve closed web pages in this window, even
across workspace renames and moves. It skips start pages and unfinished
visits. Reopening starts a fresh visit, so the page can look different.
Photon does not resubmit a form or restore its contents or Back history.

Addresses can contain private information. Closing a workspace removes
its entries. Quitting or replacing your session clears the list. Adding
workspaces keeps it. Saved sessions and recovery copies omit the list.

## Downloads

When the download arrow shows a count, press **Ctrl+J** or choose
**Session → Downloads**. Review the file name, source address and size.
The address can include private information. **Save as…** opens the Linux
file chooser. Select a new file in a writable folder. Cancelling the chooser
leaves the request available. Choose **Cancel** in the list to decline it or
stop a transfer. **Escape** closes the list while approved downloads continue.

A panel handles one download at a time. Keep its source panel open until
you see **Saved**. You can switch workspaces or open more panels. Closing
the source panel, replacing the session or quitting stops unfinished work.
There is no resume after interruption. A crash may leave a hidden temporary
directory beside the chosen file.

Photon never opens a downloaded file automatically. Existing files, paths
through symbolic links, and Photon’s profile and recovery folders are
refused. Use a local filesystem that supports private permissions. Downloads
are disabled with `--confirm`.

The list keeps up to 32 entries for this window. **Clear finished** removes
completed, cancelled and failed entries. Your saved files remain on disk,
including when you clear website data or remove a profile. Session files and
recovery copies omit the list and save destinations.

## Bookmarks

Press **Ctrl+D** or click the ribbon beside the address bar. Check the
address and edit the suggested name. Press **Enter** to save or **Escape**
to cancel. The ribbon fills when the current address is bookmarked.
Saving the same address again updates its name and moves it to the top.

Open **Bookmarks → Show bookmarks** or press **Ctrl+B**. Search by name
or address. Filtering happens locally. Select a result to see its full
address and actions. Double-click to open it, or use the keyboard.

| While looking at bookmarks | Shortcut |
| --- | --- |
| Select a result | ↑ or ↓ |
| Open in the current panel | Enter |
| Open in a new panel | Shift+Enter |
| Rename the selected row | F2 |
| Review removal of the selected row | Delete |
| Cancel the review or close the list | Escape |

**Temporary** keeps bookmarks in this window until you quit. A named
profile stores its list in `bookmarks.json` in the [profile directory](#website-profiles).
Names and full addresses are plain text. URLs may contain private search
terms or other sensitive information. The list stays out of session files.
Once opened, a page can appear in saved workspaces or session recovery.

A list holds up to 256 bookmarks or 256 KiB. Names can use up to 160 UTF-8
bytes. If the file is damaged, Photon leaves it alone. Close that profile
and back up the file before moving it out of the directory to start over.

## Website profiles

Photon starts with temporary website data on a fresh installation.
Before visiting a site, click **Temporary** in the bottom strip or press
**Ctrl+Alt+P**. Choose **New profile**, give it a name such as **Personal**
or **Work** and select **Create and use**. Each site decides whether
its sign-in lasts across launches. WebKit keeps persistent cookies,
local site storage and cached data. Session-only cookies expire on exit.

Once you have a saved profile, a normal launch asks which one to use.
**Ctrl+N** creates a profile while the picker is open. Pick **Temporary**
or press **Escape** to use temporary website data. This choice still
honors any session recovery setting you made in temporary mode.

All panels and workspaces in a window use the same profile. After visiting
a site, launch Photon again to switch. You can open different profiles
at the same time. Close one before opening it in another window. The
active name is always available in the bottom strip.

| Launch | Website data | Recovery |
| --- | --- | --- |
| `./photon` | Choose a profile if one exists | Review that profile’s saved session if enabled |
| `./photon --profile "Work"` | Use an existing named profile | Review its saved session if enabled |
| `./photon --temporary` | Temporary | Skip recovery for this launch |
| `./photon https://example.org/` | Temporary | Skip recovery |
| `./photon --profile "Work" https://example.org/` | Work | Skip recovery |

A search or `--confirm` also skips recovery. Include `--profile NAME` to
use saved site data on those launches. Invalid or busy names stop the
launch before any site opens.

To remove a profile’s cookies, local storage and cache, close its window,
launch Photon again and choose **Manage…** beside that name.
Check the name and choose **Clear site data**. This may sign you out and remove offline work.
Bookmarks, other profiles, the recovery copy and manually saved files stay
in place. Clearing local data does not delete an account on a website.

To delete the profile as well, choose **Manage…** and then **Remove profile…**.
Read the separate confirmation before proceeding. Removal also deletes
that profile’s bookmarks and session recovery copy. Save any workspaces you need first.

Photon keeps each profile in `$XDG_DATA_HOME/org.anomalous.photon/profiles/NAME`.
If the data directory is unset or relative, it uses
`$HOME/.local/share/org.anomalous.photon/profiles/NAME`. The `site` directory
contains WebKit data. Treat it as sensitive. Photon does not encrypt
it or require a password to open a profile. Other people who can use your
Linux account can also use your profiles. Removing the extracted app
directory leaves local profiles in place.

## Session recovery

Start Photon with no arguments and choose a profile if prompted.
Press **Ctrl+Alt+R**, click **Recovery off**
or choose **Session → Session recovery…**. Review what Photon will keep
and choose **Turn on**. Recovery starts off.

Photon saves a single local copy as you work and again when you quit.
Workspace names, layout, theme and current addresses are stored in plain
text. An address can include search terms and other private information.
The copy excludes cookies, form entries and browsing history. After an
unexpected exit, the most recent changes may be missing.

On the next launch, check the list of addresses. **Continue session** makes
fresh visits to those sites and resumes saving. **Not now** or **Escape**
opens a fresh desktop and pauses saving for this window. Quit and restart
to review the previous session again. Launching with an address, a search
or `--confirm` leaves recovery alone. Only one window at a time can update
the copy.

To remove the copy, press **Ctrl+Alt+R** and choose **Turn off and clear**.
Your open pages and manually saved files stay intact. Photon keeps the
preference and lock files, `settings.bin` and `settings.lock`.

Photon stores `session.photon` with those files in the named profile’s
`recovery` subdirectory. Temporary browsing keeps its own recovery files
in `$XDG_STATE_HOME/photon` or, by default, `$HOME/.local/state/photon`.
Removing the extracted app directory leaves this data in place.

If recovery is unavailable, close all Photon windows and try again.
An interrupted change to the setting can leave a copy containing addresses.
Photon leaves damaged or unexpected files alone. To reset recovery, close
all Photon windows and move only the affected recovery directory above
to a private location. You can inspect a saved `session.photon` with **Ctrl+O**
before deciding whether to keep it. Remove the moved copy when you no
longer need it.

[License](license) · [Notices](notice.md) · [Contributors](contributors.md)
