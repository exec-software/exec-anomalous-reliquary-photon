# Working on Photon

Start with [the browser decision](docs/adr/0006-linux-browser.md) and
[release gates](docs/roadmap.md). The shared Execute rules are in
[docs/agents.md](docs/agents.md). Use the Photon manifest explicitly for
audits. The starter also carries its own manifest for its bundled tools.

The package builds independently of the OS. A working hosted application
does not establish guest support. Keep the Linux provider at the boundary.
