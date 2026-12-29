# 0022 · Build a Photon page engine in Ny

Accepted for Linux development on 2026-12-28.

## Problem

The Linux application delegates website parsing, JavaScript, layout and
painting to WebKitGTK. Photon needs its own implementations for Linux
and the future Anomalous host. A new interpreter or parser also introduces
new failure modes. A successful demonstration cannot establish that a new
engine can safely process arbitrary websites.

## Decision

Build a separate executable with the same Djinn pipeline and NIL SDK.
Start with local documents, explicit input and no network, profile or
browser control API in the engine. Keep the live browser on its current
renderer while the new path matures. Give each run its own bounded DOM.
Treat HTML as data. Interpret a small, explicit subset of JavaScript only
when enabled. Unsupported script operations fail the render.

Compute styles and flow layout in Photon. Paint a list of rectangles and
text at positions chosen by Photon. The Linux preview paints directly
on NIL's native canvas. The same list also produces static SVG with
generated attributes and escaped text. The host can resize and reflow
a prepared document without granting any extra script execution.

Expose `preview` and `render` through both launchers, and `test-engine`
through Djinn in the checkout. Keep engine imports, outputs and the
build stamp separate so this path works without the browser dependencies.
The [engine guide](../engine.md) records supported syntax and budgets.

## Tradeoffs

A standalone process separates test documents from the browser session.
It does not provide an OS sandbox. Restrict this build to trusted local
fixtures. Fixed font metrics, a limited cascade and a small interpreter
will diverge from real sites. The output is useful for reproducible
geometry and pixel checks before integrating a live panel surface.

## Verification

Run the engine through Djinn in the strict VM and on native Linux. Compare
output for identical inputs. Check parsing, DOM identity and detachment,
script mutation before layout, disabled scripts, CSS precedence, narrow
reflow, escaping, refused inputs and work limits. Rasterize a fixture and
inspect the visible result with no WebView provider. Run the existing
browser tests separately before changing the daily browser.
