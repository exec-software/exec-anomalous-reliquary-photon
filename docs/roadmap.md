# Photon release gates

The Linux development build is v1-rc.1. Qualifying v1 requires separate
evidence for the host, the browsing experience and the guest.

## Linux development build

- A Ny session owns the Lambda toolbar, light and dark fields, page slots
  and paired view. One command builds native and NIL VM executables.
- Dimension stages the HTML and application modules, matches explicit
  navigation operations and discovers the repeatable page in Reactor.
  See [Dimension's web navigation decision](https://github.com/exec-software/exec-anomalous-dimension/blob/a5b16d18c8fe209018e01cf1344c212520cf79b6/docs/adr/0010-explicit-web-navigation.md).
- [NIL Framework #98](https://github.com/exec-software/exec-nilf/pull/98) and
  [NIL WebView #5](https://github.com/exec-software/exec-nilf-webview/pull/5)
  supply opt-in Linux browser navigation. Photon needs engine-owned
  form submissions, frame handling, history, top-level URL notifications
  and keyboard focus transfer between mounted controls. Keep the SDK and
  provider revisions paired until the public SDK includes those features.
- The [browser checks](../tests/browser.py) exercise real input on both
  execution routes using a loopback fixture. The [package guide](linux-package.md)
  covers the separately launchable native directory.

## Open gates

1. **Linux qualification.** Repeat the suite on the released SDK and
   provider. Verify Wayland and X11, keyboard navigation, screen reader
   behavior, scaled displays, long sessions and process recovery.
2. **Browsing policy.** Define site permissions, new windows, downloads,
   storage, data clearing, profile isolation and certificate reporting.
   Review the browser boundary before recommending use with sensitive data.
3. **Anomalous host.** Supply a guest web renderer, map page slots into
   Lambda, and bind each external visit to an address-scoped navigation
   grant. Exercise refusal, revocation and teardown on the target.
4. **OS integration.** Pin a verified component revision at
   `reliquary/photon`, update the consuming build and demonstrate the
   installed artifact in Anomalous.
