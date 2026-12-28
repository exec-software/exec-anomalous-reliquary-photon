# 0016 · Keep bookmarks with the website profile

Proposed for the Linux development build on 2026-12-28.

## Problem

A saved workspace restores a layout. Sometimes you just want to find a
favorite page by name and open it beside what you are already reading.
Using recovery for that would also require saving every open address.

## Decision

Let **Ctrl+D** capture the current web address in a review with an editable
name. Freeze the address while the review is open, even if the page
navigates. Reuse the existing bookmark for an exact address match. Show a
searchable list with **Ctrl+B**. Open a selection in the active panel or a
new one. Keep filtering local and make removal a separate confirmation.

The trusted Dimension control owns the interface. Ny owns the reviewed
address, the list and the operation. Resolve list actions against the
displayed collection, using the same epoch checks as workspace actions.
A visit uses the normal navigation path. A website cannot supply a bookmark
command, and opening a list never fetches a website or its icon.

Keep bookmarks in memory for temporary browsing. In a named profile,
use the existing exclusive lease and a private, durably replaced
`bookmarks.json` at the profile root. The `photon.bookmarks.v1` object
has a schema and an ordered items array of title and url pairs. Require
explicit HTTP or HTTPS addresses, unique by exact URL, and names up to
160 UTF-8 bytes. Bound the collection to 256 entries and 256 KiB.
Refuse to overwrite an unreadable or invalid collection. Preserve
bookmarks across a site-data clear. Disclose their deletion when removing
the profile. Keep the list out of session exports and recovery files.

## Tradeoffs

The list is local to one profile and stored in plain text. Names and URLs
can disclose private information. An opened bookmark becomes an ordinary
page and its address can then appear in a saved workspace. The limits keep
the initial list compact enough for the trusted control to filter locally.
Separate addresses that differ only in a query or fragment stay distinct.

## Verification

Run `./photon smoke` for the model, file checks and browser regressions.
Run `python3 -B tests/bookmarks.py` against both execution routes, then
repeat with `--package` and a relocated Linux build. Use private profiles,
a private display and a loopback origin. Check cancellation, editing,
keyboard filtering, opening, restart, profile isolation, cleanup and
the absence of network requests during review.
