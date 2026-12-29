# 0019 · Keep build paths out of Linux packages

Accepted for the Linux development build on 2026-12-28.

## Problem

The previous compiler embedded absolute checkout and SDK paths in ordinary
native executables. A build under a developer’s home directory could ship
their account name and directory layout. Publishing from specially named
temporary paths worked, but a normal local rebuild could leak them again.

## Decision

Use the paired compiler and project driver in
[NIL Framework 9deb088](https://github.com/exec-software/exec-nilf/blob/9deb08819a5c110c0a2e342130a7b4b9ae28e3d5/docs/design/NIL-0244-portable-application-builds.md).
Keep the default basename and line labels. Leave compiler diagnostics
and the explicit debug build policy with NIL. Keep the existing Dimension,
Web and WebView pins. Cache each NIL parent in a revision-specific
directory so an SDK upgrade can leave a previous checkout intact.

Check the native browser and the separate WebView provider against
the checkout, SDK and dependency roots before creating the portable
directory. Include resolved SDK generations and the native tree beside
the WebView Matrix sources. The Debian package uses this same step. Reject a match without rewriting either
binary. A developer can still run local builds for debugging.

## Tradeoffs

Basenames are less specific than full paths. Each SDK source checkout
uses additional disk space. A check for known roots catches this regression
without forbidding every absolute path a program might legitimately use.
It cannot identify unrelated, compressed or encoded private information.

## Verification

Validate the assembled SDK, including its source revision and all 21
source units. Run the Djinn tests and the Xvfb browser, workspace,
profile, recovery, bookmark, capacity and download checks. Build the
portable directory and Debian package from a normal home directory.
Check the packaged browser and provider and launch the installed desktop
entry with a loopback URL. Exercise paths with spaces, a symlinked SDK
and a failure in each native object. Require no package after refusal.
