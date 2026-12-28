# 0010 · Build Photon with the assembled NIL Framework

Accepted for the Linux development build on 2026-12-28.

## Problem

[NIL Framework #104](https://github.com/exec-software/exec-nilf/pull/104)
moved 21 source directories into separately versioned repositories. A
checkout of the parent alone can leave empty tool and library directories.
Tracking each unit’s default branch would mix revisions the parent never
selected. Photon also imports two independent Matrix packages and uses
a specific Dimension SDK.

## Decision

Pin the NIL parent in the Linux dependency script. Provide an optional
`./photon sdk` command that populates its recorded Git submodules and
runs the framework’s own SDK builder with LLVM. Check the mounted
commits against the parent’s unit manifest before compilation. Install
the resulting flat development SDK in the ignored project runtime.
Keep support for a caller-supplied `NIL_SDK` and ordinary offline builds.
Leave manually staged SDK directories and links to external SDKs in place.

The assembled compiler reports NIL0002 when both the text and file I/O
modules supply `ends_with` in the session dispatcher. Import only the text
module there. File operations remain in the Linux host.

Use the merged Web and WebView revisions separately. Keep Dimension’s
SDK pin for the desk and HTML interfaces. Photon depends on the public
SDK and Matrix imports. It does not own a second list of NIL units.

## Tradeoffs

A local SDK build needs extra downloads, disk and compile time. An
existing compatible SDK avoids those costs. A change in component
versions is explicit and requires testing the assembled SDK with the
WebView provider. A development build does not qualify a NIL release.

## Verification

From a fresh clone run the documented setup, SDK and dependency commands.
Check a second run against initialized units and confirm a changed unit
is refused without discarding local edits. Check the published SDK source
revision and cleanliness. Run `./photon smoke`, both file chooser tests
and the capacity test, then exercise an extracted package without the SDK.
