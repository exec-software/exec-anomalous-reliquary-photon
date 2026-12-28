# 0015 · Choose a website profile on Linux

Proposed on 2026-12-28.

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
Require a second action before clearing website data in an inactive profile.
Keep its recovery setting, workspaces and manually saved files separate.

## Tradeoffs

A profile belongs to one running process. Switching accounts requires a
new Photon launch. All panels and workspaces in that process share the
chosen website data. Local profiles do not isolate people who share the
same operating system account. The site's cookie policy determines whether
a sign-in survives a restart. Session-only cookies should expire.

## Verification

On private Xvfb displays, test both the strict NIL VM and the native build,
then extract the package elsewhere and repeat. Use a loopback fixture to
check persistent and session-only cookies, local storage, isolation between
two named profiles and temporary browsing, concurrent access, cancellation
and confirmation of clearing, and reviewing recovery before site access.
Use temporary data directories and synthetic preferences throughout.
