# 0030 · Change presentation through element classes

Accepted for Linux development on 2026-12-29.

## Problem

Photon can recalculate styles after a click. A script that wants to switch
between two existing styles still has to rewrite a style element. That
reparses stylesheet text and makes it awkward to hide one subtree while
preserving its identity and listeners.

## Decision

Keep the HTML class attribute as the single source of truth. Expose
`className` as an exact string and support direct `classList` calls for
`contains`, `add`, `remove`, `toggle` and `replace`. Use the same ASCII
whitespace tokenization and size limits for the DOM and CSS. A list
operation reads the current attribute, validates its arguments and builds
a new ordered set before writing. Preserve the spelling on reads, failed
replacement and a forced toggle that leaves membership unchanged. Follow
the [DOM token list](https://dom.spec.whatwg.org/#interface-domtokenlist)
and [ordered set replacement](https://infra.spec.whatwg.org/#set-replace)
rules for these operations.

Count a property access or method call as one DOM operation. Validate
syntax in every branch and preserve lazy execution. After a successful
click, the existing cascade and layout passes rebuild visible controls
and publish a fresh revision. The worker owns the DOM and returns only
checked paint and control data.

## Tradeoffs

Accept string tokens and a boolean force argument. Standalone add and
remove calls take one to eight tokens. No general attribute setter,
arbitrary property lookup, list aliases or implicit type conversion.
Limit a class value to 1,024 bytes and 64 whitespace-separated tokens
before deduplication. Preserve the 32-attribute ceiling. Rebuilding a
small list on demand avoids a second mutable copy of the same attribute.

## Verification

Run the DOM, CSS, class and listener tests in the strict NIL VM and
native Linux. Compare raw spelling, ordering, membership and return
values with a real browser. Check invalid tokens and failed writes
leave the prior attribute intact. Exercise hidden and restored controls
with real input, reflow and restart. Repeat in the packaged application
with scripts both off and on, and verify the script-free network path.
