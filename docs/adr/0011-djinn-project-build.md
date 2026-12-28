# 0011 · Build and test Photon through Djinn

Accepted for Linux development on 2026-12-28.

## Problem

The source launcher invoked NIL directly. The original bundled Djinn
could read a NIL manifest but could neither stage Dimension’s imports
nor request both outputs with loose VM bytecode. Its replacement also
rejects a directory link at the root of the runtime during source checks.
The SDK publisher put just such a link there.

## Decision

Use the [published Execute kit](https://github.com/exec-software/exec/commit/b1544f1ca078d34c90cca51ac9e07c5f2b9795e1)
and its [project driver](https://github.com/exec-software/exec/blob/b1544f1ca078d34c90cca51ac9e07c5f2b9795e1/docs/projects.md).
Keep the bundled tool, providers and source together. Declare executable
build and test recipes in [Photon’s manifest](../../djinn.photon.nildata).
Djinn checks the project before dispatch. The recipes stage imports and
use NIL as the compiler toolchain. Setup and dependency downloads remain
explicit. A build never fetches missing source repositories.

The launcher uses Djinn for builds, tests and native package compilation.
A matching source launch can reuse completed artifacts. Test runs compare
freshly staged imports before reusing them. Djinn packages the selected
Git sources. The Linux distribution adds the renderer, assets and notices
with the existing native packaging command.

Publish the SDK at `.execute/djinn-runtime/nil-sdk/bin`. Its version store
and link stay together inside a real SDK directory. Upgrade only a
recognized, clean publication from [ADR 0010](0010-nil-source-units.md).
Preserve manually installed directories and external SDKs. No change to
Djinn’s source scanner is needed.

## Tradeoffs

The project driver requires Python and runs separate check, build and
test commands. Source archives omit the starter kit and require an
external Djinn. The native Linux distribution runs without build tools.

## Verification

Run setup and the dependency steps in [the build guide](../../readme.md#build-from-source).
Run Djinn inspect, check, build, test and package. Repeat using an
initialized checkout with Git network access disabled. Check that the
archived source builds with an external kit. Exercise SDK migration and
refusal cases with `python3 -B tests/sdk.py`. Run the loopback smoke test
and verify the native package on a private display. When opening a new
panel, wait for the original page to report loss of focus. Check the
selection on the private X display before replacing an address. After resizing,
target a point inside the newly sized east panel’s button that was
outside the button at its previous width. Require one real click and the
expected in-page counter on each return.
