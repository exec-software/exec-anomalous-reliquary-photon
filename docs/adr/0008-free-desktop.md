# 0008 · Make each workspace tab a free desktop

Accepted for the Linux development build on 2026-12-27.

## Problem

One tab per page and a fixed split cannot express a research session in
which several pages stay visible together. A desktop for each tab can.
The embedded GTK pages also need to retain their history, scroll position
and input state while their positions and visibility change.

## Decision

Follow Lambda's [free desktop](https://github.com/exec-software/exec-antimatter/blob/master/lambda/docs/LAM-0009-desktop-is-the-root.md)
and use the Dimension desk strip for workspace identity, labels, selection
and generation. A workspace owns an ordered set of page panels. The front
panel receives navigation commands. Keep each free rectangle in thousandths
of the available desktop, separate from temporary Stage and side-by-side
presentation. Moving a panel between workspaces keeps its live view.

The Linux host supplies a dark field by default and an optional light field.
Its address entry and navigation commands belong to the host. The Anomalous
host will supply address entry through the UNIBAR and check guest permissions.
Keep all of those controls outside the web content.

Use NIL UI free placement to stack mounted controls without recreating
the web engine. Trust only application-owned documents for commands and
check the source panel and workspace generation. Keep invisible pages alive
while a different workspace is selected.

A session file is an explicit snapshot of the named workspaces, theme,
panel arrangement and current addresses. Require a file choice to save or
open. Validate the whole file and review the replacement before navigating.
Keep permissions, form data, cookies and engine history out of the snapshot.

## Tradeoffs

Additional trusted controls consume memory. Keep the development limit of
12 live panels across up to ten workspaces. Saved addresses can contain
sensitive query parameters. The format is plain text and a restored page
is a new HTTP(S) visit. Restoring a session cannot repeat a form submission.

## Verification

Run the model, archive and GUI tests with `./photon smoke`. Verify that a
desk switch leaves the previous workspace's live content intact. Move,
resize, fold, raise and expand panels, then switch out of Stage. Check that
the free layout survives. Save and reopen a session and verify names, selected
workspace, addresses, theme and rectangles. Try cancelling a restore and
opening an invalid file. Both must leave the working session intact.
