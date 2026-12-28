# 0013 · Cycle through live panels and reorder workspaces

Accepted for the Linux development build on 2026-12-28.

## Problem

Raising a panel moves it to the front of the stack. Walking that stack
while changing it can skip panels or bounce between the same two pages.
Users also need to rearrange workspace tabs without rebuilding the session
and losing the state of live documents.

## Decision

Use Ctrl+F6 and Ctrl+Shift+F6 to move forward and back through the bottom
strip of the active workspace. Order that strip by panel ID, independently
of stacking. Keep the relative order of IDs when an import or selective
save assigns fresh ones. Unroll the destination, raise it and transfer
keyboard focus. Keep Stage on the chosen page. Preserve the sides of a
pair until the user chooses a page outside it.

Drag a workspace title to a new slot, or use Ctrl+Shift+Left or Right
while the title has keyboard focus. Keep the preview in the trusted
controls. Reject a stale session epoch or strip generation. On release,
give [Dimension](https://github.com/exec-software/exec-anomalous-dimension/blob/e0e1b4615d3d5f5967be6b688f312a07b36fa697/docs/adr/0018-desk-reordering.md)
the workspace identity and final zero-based position. Match Photon's
workspace array to the returned strip by ID. Moving a tab leaves live controls,
addresses, page history, workspace identities and selection intact.

## Tradeoffs

A panel moved to another workspace joins the strip in creation order.
The strip stays predictable as pages overlap. The last panel in the
stored stack remains the front panel. Existing session files represent
both orders without a format change. Number shortcuts follow the new
workspace positions.

## Verification

Run `./photon test` and `python3 -B tests/navigation.py` on the strict VM
and native Linux. Exercise wrapping
in both directions, sparse IDs, folded panels, Stage and pairs. Check
invalid moves, selection, strip generation, saved order and import.
Use real keyboard and pointer input with loopback pages under Xvfb.
Confirm the selected page receives typing and other pages stay loaded.
Cancel a drag and move a background tab. Repeat on the relocated package.
