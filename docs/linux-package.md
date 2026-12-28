# Photon for Linux

This is a pre-alpha x86-64 build of the [Photon web browser](https://github.com/exec-software/exec-anomalous-reliquary-photon).
It uses the system GTK 4 and WebKitGTK 6.0 libraries. Keep the extracted
directory together. Launch from a graphical session with the following command.

```sh
./photon
```

Photon opens on a dark desktop. The half-circle button switches to light.
Use **Ctrl+L** to enter an address or search. Searches go to DuckDuckGo.

- **Ctrl+T** opens a panel. Drag its title to move it and a lower corner
  to resize it. Click a panel in the bottom strip to bring it forward.
  **Ctrl+F6** and **Ctrl+Shift+F6** follow that strip forward and back,
  unrolling the destination and moving keyboard focus with you.
  **Ctrl+W** closes the selected panel.
- **Ctrl+N** creates a workspace. Use its pencil to rename it. Switch with
  **Alt+1** through **Alt+0**. **Ctrl+Shift+W** asks before closing a workspace.
- Drag a workspace title to the highlighted edge of another tab. **Escape**
  cancels a drag. With a title focused, **Ctrl+Shift+Left** and
  **Ctrl+Shift+Right** move it one place. Number shortcuts and saved
  sessions follow the new order.
- **Ctrl+E** shows every workspace. Filter by name or address, use the
  arrow keys and press **Enter** to jump to a live page. **Move to…**
  sends a panel to another workspace or a new one. **Escape** goes back.
- Double-click a panel title to fill the desk. **Ctrl+Shift+S** puts the
  front two panels side by side. **Escape** restores their positions.
  **Ctrl+Shift+T** replaces the layout with tiles.
- **Ctrl+S** saves the whole session. **Ctrl+Alt+S** opens **Save workspaces…**
  with the current workspace checked. Review the addresses, check the
  workspaces you want and choose **Save selected…**. The file includes names,
  theme, layout and addresses in plain text. URLs can contain private information.
- **Ctrl+O** shows every saved
  address. Select workspaces and choose **Add to session** to open those
  addresses alongside your live pages. **Replace session…** asks before
  closing all open pages and restoring the entire file and its theme.
  Cookies, form data and history stay out of the file.
- **Ctrl+R** reloads the page. **Ctrl+H** goes Home. **Ctrl+Q** quits.
  Save before quitting if you want to reopen the layout later.

Try the included `Optics.photon` with **Ctrl+O**. It opens a Wikipedia
article next to a start page with two more workspaces ready to use.
Review the address before accepting.

Pass one address on the command line, for example `./photon https://example.org/`.
The optional `--confirm` mode asks before opening a link or redirected address
as a fresh visit. Use normal mode for sites that submit forms.

Up to twelve panels across ten workspaces share one temporary WebKit
session. A workspace does not isolate logins. Use this development build
for testing. You can
remove it by removing the extracted directory.

[License](license) · [Notices](notice.md) · [Contributors](contributors.md)
