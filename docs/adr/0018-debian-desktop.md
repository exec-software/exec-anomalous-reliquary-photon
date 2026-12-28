# 0018 · Package and update the Linux desktop browser

Accepted for the Linux development build on 2026-12-28.

## Problem

The portable directory runs on its own, but a daily Linux installation
also needs a stable launcher, an application menu entry and a way to take
the next build. A manually assembled package can drift from the portable
build. Replacing files in place can mix a new provider with an old client
or leave the launcher broken after a failed upgrade.

## Decision

Build the Debian package from the same Djinn-built directory as the
portable release. Install it under `/usr/lib/anomalous-photon` with a
relative `/usr/bin/photon` link. Ship the Photon icon and one desktop
entry for HTTP and HTTPS. Leave default browser selection to the user.
Resolve library dependencies from both native objects on the build host
and require at least WebKitGTK 2.44. Map the rolling version to Debian's
ordering with a timestamp for successive local builds.

Support a separate per-user installation for development. Take a trusted
Photon package, check host dependencies and install into a private sibling
directory with its own dpkg database. Check the payload and launcher
before publishing it. Keep stable links and a local desktop entry outside
the package. Exchange complete installation directories on upgrade and
keep the previous directory available for rollback. Leave profiles,
recovery files, downloads and custom menu settings alone.

## Tradeoffs

The package targets amd64 Debian-family distributions with compatible
library packages. A user-local installation needs Linux directory exchange
support for updates and is managed separately from APT. Keeping previous
builds costs disk space. Rolling back the executable does not roll back
website or session data. Close Photon before switching builds.

## Verification

Follow the [Debian build steps](../../readme.md#debian-builds-and-updates).
The [package test](../../tests/debian.py) checks metadata, dependencies,
checksums, launcher and icon. Its GUI mode installs the package in a
disposable home, launches the desktop entry, checks the native process,
renders a loopback page and quits. The [installer test](../../tests/install_user.py)
covers interruption, foreign entries, a missing library, corruption,
version ordering, rollback and preservation of user files. Run Djinn
check and test separately. Compare the extracted payload with the
portable build and verify the prior package can be upgraded.
