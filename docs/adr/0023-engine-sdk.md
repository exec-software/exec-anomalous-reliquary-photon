# 0023 · Use NIL scalar conversion and defer audio in the preview

Accepted for Linux development on 2026-12-28.

## Problem

The first Photon engine used its own UTF-8 encoder because the native
compiler at 08d7349 could not assemble `Convert.i32_to_char`. Opening the
canvas also loaded ALSA and opened a playback device even for a silent
document. The preview has no audio feature.

## Decision

Use the [NIL SDK at dfe247b](https://github.com/exec-software/exec-nilf/commit/dfe247bdf0af07c98c0f9a824b09b695aae8d98a).
Keep HTML character reference handling in Photon, including legacy numbers,
replacement of invalid values and conversion of zero to U+FFFD. Pass each
resulting scalar to NIL and append its UTF-8 bytes to the existing buffer.
Use NIL's deferred audio initialization without changing canvas calls.
The framework records the [scalar checks](https://github.com/exec-software/exec-nilf/blob/dfe247bdf0af07c98c0f9a824b09b695aae8d98a/docs/design/NIL-0254-unicode-scalar-routes.md)
and [audio checks](https://github.com/exec-software/exec-nilf/blob/dfe247bdf0af07c98c0f9a824b09b695aae8d98a/docs/design/NIL-0256-canvas-audio-checks.md).

## Tradeoffs

This removes a second encoder and creates a small temporary string per
decoded reference. The parser still makes one forward pass over reference
data. Developers with an older SDK need to run `./photon sdk` or update
their `NIL_SDK` override. The existing managed generation remains available.

## Verification

Run `./photon test-engine` on the strict VM and native Linux. Compare bytes
at both sides of the surrogate range, U+10FFFF, overflow, zero and adjacent
multibyte text. Run `python3 -B tests/engine_preview.py` and compare the
rendered sample across both routes and the unpacked Debian payload.

To observe audio independently, compile NIL's `tests/game/alsa_fixture.cpp`
as a private `libasound.so.2` with `c++ -std=c++17 -shared -fPIC`. Launch
each preview with only that child using the fixture directory at the
front of `LD_LIBRARY_PATH`. Give each run a new writable working directory
and inspect `alsa.events` after exit. With 08d7349 the fixture recorded a
load and a device open on both routes. With dfe247b it recorded no events.
Keep the fixture outside installed libraries and the user's browser.

Run the full Djinn test suite and the existing browser checks because both
executables use the updated SDK.
