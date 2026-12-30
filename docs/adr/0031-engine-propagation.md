# 0031 · Dispatch button clicks along their element path

Accepted for Linux development on 2026-12-29.

## Problem

A local document has to register a separate listener for each button.
A shared control group needs to know which button was activated and to
keep its place in the event order even when a listener changes the DOM.

## Decision

Allow click listeners on elements. Only a visible, enabled button with
a listener on itself or an ancestor can expose a control. The existing
one-use press still identifies a painted button group. A label inside
a button activates that button, as does keyboard input. No raw pointer
coordinates or script-selected targets cross the worker boundary.

Snapshot the button and its element ancestors before running any code.
Follow the [DOM dispatch order](https://dom.spec.whatwg.org/#concept-event-dispatch)
for this path. Visit capture listeners from the outermost element inward,
then ordinary listeners from the button outward. Both visits at the
button are at-target. Keep registration order for each visit. A stop
ends propagation after that visit, and an immediate stop skips the
remaining listeners too.

Accept zero or one arrow parameter and an optional literal boolean
capture flag. Expose the target, current element, phase, type, bubbling
flag and two stop methods through the parameter. Keep dispatch state
private to one press. Retain the shared statement and DOM operation
budgets and recompute styles once, after successful dispatch.

## Tradeoffs

After registration, mark which elements have a listener on their path
in one pass from parent to child. Recheck attachment, visibility and
disabled state before accepting a click. If the DOM later supports moving
elements, inserting new buttons or changing registrations, update this
index on those changes.

A fixed path costs at most 48 element IDs. Scanning up to 32 listeners
on each visit keeps ordering simple and avoids mutable per-node caches.
The event parameter can supply ordinary values and element handles.
Scripts cannot retain the event itself. There are no synthetic events,
listener changes during dispatch, default actions, option objects,
document or window listeners. Network previews still run without scripts.

## Verification

Check both NIL execution routes and compare ordered traces with WebKitGTK.
Include capture and bubble stops, multiple listeners, detachment during
capture, disabled buttons, skipped branches and shared resource limits.
Exercise a delegated button with mouse and keyboard before and after
resize in the packaged browser. Confirm stale activation is refused and
restart restores the original document. Repeat with scripting disabled.
