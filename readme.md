# Photon

Photon is a Linux-first web browser for [Anomalous](https://github.com/exec-software/exec-anomalous).
It brings Lambda's quiet field and single control bar to web browsing.
The application is written in Ny on the [NIL Framework](https://github.com/exec-software/exec-nil-framework).

**Pre-alpha · v1-rc.1.** This checkpoint establishes the Reliquary
package. The Linux host is in development. There is no native Anomalous build yet.

[Roadmap](docs/roadmap.md) · [Architecture](docs/adr/0006-linux-browser.md) ·
[Support Execute Software on Ko-fi](https://ko-fi.com/execsoftware)

## Verify the project

On x86-64 Linux, run these commands from a clean checkout.

```sh
sh setup.sh --name photon
.execute/djinn.an inspect
.execute/djinn.an audit --config djinn.photon.nildata
```

[MIT](license) · [Notices](notice.md) · [Contributors](contributors.md)
