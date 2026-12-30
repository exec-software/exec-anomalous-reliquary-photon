# 0027 · Follow links in the isolated page engine

Accepted for Linux development on 2026-12-29.

## Problem

A preview can fetch one trusted loopback page. Following a link requires
knowing the address after redirects, the document the user actually saw
and the origin they authorized. A renderer cannot be allowed to open a
connection or turn arbitrary text into a control command. Anomalous and
Linux will have different ways to obtain bytes.

## Decision

Separate a single HTTP exchange from origin policy, redirect processing
and body validation. Give the transport an approved endpoint, request
bytes and a shared cancellation and deadline budget. Return a bounded
stream to the same decoder on every hop. Test that boundary offline.
At [Anomalous e3b0e64](https://github.com/exec-software/exec-anomalous/blob/e3b0e64b6f4c682c688a007e9667862237d03198/docs/adr/0351-the-gate-an-arrival-passes.md)
the kernel has no application stream service for this operation yet.

For a network layout only, permit an optional length-delimited A1 table
before the existing P1 paint list. It identifies text operations and
untrusted references. The broker resolves them against the final response
and retains only destinations inside the original loopback origin. Pass
only the approved operation numbers to the trusted shell. It checks each
against the decoded drawing list. Activation carries a generation, width
and operation number. No URL travels from the controls to the broker.

Keep up to 32 requested addresses in the broker during this preview.
Follow the browser's existing rule that a visit includes an attempted
load. Back and Forward fetch those addresses again, including redirects.
A new visit after Back replaces the forward branch. Reload retries the
current entry. Stop keeps history. Permanent dismissal releases it.

## Tradeoffs

An explicit gesture can still cause a server-side action. Keep this
limited to trusted local fixtures, with scripts off and no saved history.
Restrict hit testing to text. Unsupported destinations stay inert.
Navigation re-fetches each entry and does not restore scroll positions.

## Verification

Exercise a scripted transport and a real local listener. Assert the exact
requests after redirects, a nested link, Back, Forward, Reload and a branch.
Reject a stale click after reflow or replacement. Confirm that unapproved
ports receive no connections and that Home cancels an in-flight link.
Run both NIL execution routes and repeat the live checks on the extracted
Debian package. Keep local file and ordinary browsing checks in the run.
