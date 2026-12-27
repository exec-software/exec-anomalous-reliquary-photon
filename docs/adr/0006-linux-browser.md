# 0006 · Host Photon on Linux behind Dimension

Accepted for the first development build on 2026-12-27.

## Problem

A browser needs an editable address, navigation history and a live rendering
engine. Anomalous has a hosted application kit and a Lambda package model.
Its guest cannot yet run the Linux WebKit provider. We need to exercise real
pages while keeping the application portable.

## Decision

Name the browser Photon. Package it independently as
`exec-anomalous-reliquary-photon` using the Execute Starter Kit. Use Ny for
the session, address policy and navigation decisions. Declare a repeatable
page card in Dimension. Follow the public Lambda design records for the
field, unibar, theme roles and controls.

On Linux, place trusted, bundled controls and web content in separate
Dimension HTML controls owned by a NIL UI window. Only the local control
can issue browser commands. A page message cannot authorize a navigation.
Use the platform's WebKitGTK through NIL WebView, keeping native handles
out of the application.

## Tradeoffs

An extra view gives the bar its own focus, layout and event queue at a
memory cost. The Linux provider determines site compatibility. A request
without reliable frame or gesture information needs an explicit decision
before opening as a top-level document. The app declaration describes
capabilities for a future host. It cannot grant them.

## Verification

Check the package in Dimension Reactor. Exercise address handling and history
in the VM and a native executable. In a real GTK session, serve two local
documents and verify navigation, refusal, tab isolation and shutdown. Keep
the guest gate open until an Anomalous host can perform the same operations.
