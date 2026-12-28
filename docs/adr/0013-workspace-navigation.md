# 0013 · Cycle through live panels and reorder workspaces

Proposed for the Linux development build on 2026-12-28.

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

Drag a workspace title to a new slot. Keep the preview in the trusted
controls. Commit one move on release using the original session epoch,
workspace identity and final zero-based position. Use Dimension's desk
strip as the authority for order and selection. Keep Photon's workspace
array aligned with it. Changing position must leave live controls,
addresses, page history, workspace identities and selection intact.

## Tradeoffs

A panel moved to another workspace joins the strip in creation order.
The strip stays predictable as pages overlap. The last panel in the
stored stack remains the front panel. Existing session files represent
both orders without a format change. Number shortcuts follow the new
workspace positions.

## Verification

Run the Djinn checks on the strict VM and native Linux. Exercise wrapping
in both directions, sparse IDs, folded panels, Stage and pairs. Check
invalid moves, selection, strip generation, saved order and import.
Use real keyboard and pointer input with loopback pages under Xvfb.
Confirm the selected page receives typing and other pages stay loaded.
Cancel a drag and move a background tab. Repeat on the relocated package.
