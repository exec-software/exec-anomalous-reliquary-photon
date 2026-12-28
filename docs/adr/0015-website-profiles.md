# 0015 · Choose a website profile on Linux

Accepted for the Linux development build on 2026-12-28.

## Problem

A recovered workspace can reopen a site, but the temporary web session
forgets the site's own preferences and sign-in cookies when Photon exits.
Sharing a single persistent store would also mix separate users' or
projects' website data and blur the boundary with the trusted controls.

## Decision

Offer named website profiles in the Session menu and on the desktop.
Choose one before browsing. A regular launch with saved profiles shows a
picker before opening a recovery copy. A fresh installation and an
unqualified command-line visit keep the existing temporary website store.
Allow an explicit profile name on the command line. Fail on an invalid,
unavailable or busy profile without opening any site.

Use the shared Dimension HTML control and an explicit NIL WebView profile
mount for websites. Keep application documents on the ordinary ephemeral
mount. Let WebKit manage persistent cookies and site storage. Photon never
copies them into a workspace file. Keep a separate, opt-in recovery store
for each profile and an exclusive writer lock for the lifetime of the app.
Place each profile in a private directory below the Linux data root at
`org.anomalous.photon/profiles/NAME`. Keep website storage under `site`
and recovery under `recovery`. The app ID keeps this tree separate from
the original temporary session’s `photon` state directory even if Linux
uses the same directory for data and state.

Acquire the inactive profile’s lock when opening **Manage…**. Keep it
through cancellation or confirmation, so another window cannot reuse the
name during review. **Clear site data** leaves the profile and recovery
copy in place. **Remove profile…** requires a separate review before
deleting both. Refuse unexpected files in the profile or recovery root.
The storage format uses a private version marker and a stable lock file.

## Tradeoffs

A profile belongs to one running process. Switching accounts requires a
new Photon launch. All panels and workspaces in that process share the
chosen website data. Local profiles do not isolate people who share the
same operating system account. The site's cookie policy determines whether
a sign-in survives a restart. Session-only cookies should expire.
Local storage is sensitive and unencrypted. Clearing does not sign out
other devices. Deleting a directory tree can fail after some entries
have been removed. Report failure when cleanup is incomplete.

## Verification

On private Xvfb displays, test both the strict NIL VM and the native build,
then extract the package elsewhere and repeat. Use a loopback fixture to
check persistent and session-only cookies, local storage, isolation between
two named profiles and temporary browsing, concurrent access, cancellation
and confirmation of clearing and removal, and reviewing recovery before
site access. Use temporary data directories and synthetic preferences.

```sh
./photon smoke
python3 -B tests/profiles.py
python3 -B tests/profiles.py --package ../Photon-linux
```
