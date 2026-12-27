# Working on Photon

Start with [the Linux host](docs/adr/0006-linux-browser.md),
[engine navigation](docs/adr/0007-engine-navigation.md) and the
[release gates](docs/roadmap.md). The shared Execute rules are in
[docs/agents.md](docs/agents.md). Audit with `djinn.photon.nildata`.
The starter also carries a manifest for its bundled tools.

Keep these boundaries intact when changing navigation.

- A committed page can still have a pending Dimension operation. Stop and
  drain it before loading a new typed address. Remounting loses history.
- Back can restore a stopped document with a commit followed by a cancelled
  load. Probe a real interaction before deciding that the page is unusable.
- The embedded provider can report a requested URL and a cancelled operation
  in either order. Keep the control alive to collect both notifications.
- GTK routes keystrokes to a view. DOM focus chooses an input inside that
  view. Test Ctrl+L after filling in a website form.
- The application declaration and Reactor discovery exercise the host
  contract. Only a working guest and an installed component close the
  Anomalous integration gate.
