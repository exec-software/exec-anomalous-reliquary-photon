# Photon for Linux

This is a pre-alpha x86-64 build of the [Photon web browser](https://github.com/exec-software/exec-anomalous-reliquary-photon).
It uses the system GTK 4 and WebKitGTK 6.0 libraries. Keep the extracted
directory together. Launch from a graphical session with the following command.

```sh
./photon
```

Type an address or search term and press Enter. Searches go to DuckDuckGo.
Use **Ctrl+T** for a new tab, **Ctrl+L** to type an address, **Ctrl+W** to
close a tab, **Ctrl+R** to reload, **Ctrl+H** for Home and **Ctrl+Q** to quit.
Open two pages, then press **Ctrl+Shift+S** to view them side by side.
Select a tab to direct the toolbar to that page.

Pass one address on the command line, for example `./photon https://example.org/`.
The optional `--confirm` mode asks before opening a link or redirected address
as a fresh visit. Use normal mode for sites that submit forms.

Tabs share a temporary WebKit session. Photon has no user profiles, download
manager or saved session. Use this development build for testing. You can
remove it by removing the extracted directory.

[License](license) · [Notices](notice.md) · [Contributors](contributors.md)
