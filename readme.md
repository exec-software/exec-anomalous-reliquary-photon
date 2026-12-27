# Photon

Photon is a Linux-first web browser for [Anomalous](https://github.com/exec-software/exec-anomalous).
Open two pages, press **Ctrl+Shift+S**, and read them side by side. Each
keeps its own live document and Back history. Select a tab to direct the
address bar to that page.

![Photon's light Lambda start page on Linux](docs/photon.png)

**Pre-alpha · v1-rc.1.** The Linux app runs as a native executable and in
the NIL VM. The Anomalous guest port is still ahead. This development
build uses candidate APIs and is intended for testing.

Photon is written in Ny on the [NIL Framework](https://github.com/exec-software/exec-nilf).
It uses [Dimension](https://github.com/exec-software/exec-anomalous-dimension)
to declare a repeatable page card and mount separate controls for the
toolbar and websites. The Linux renderer is WebKitGTK. The local start
page and toolbar follow [Lambda's design records in Antimatter](https://github.com/exec-software/exec-antimatter/tree/master/lambda/docs).
The half-circle button switches between light and dark.

## Run the Linux package

Extract the whole directory on x86-64 Linux with GTK 4 and WebKitGTK 6.0
installed. Run `./photon` in the extracted directory from a graphical
session. No SDK is needed to run a packaged copy.

| Command | Shortcut |
| --- | --- |
| Type an address or search | Ctrl+L |
| Open or close a tab | Ctrl+T or Ctrl+W |
| Reload the selected page | Ctrl+R |
| Show the local start page | Ctrl+H |
| Pair two loaded tabs or return to one | Ctrl+Shift+S |
| Quit | Ctrl+Q |

The address bar accepts HTTP and HTTPS. Bare domains use HTTPS. Type a
scheme for a single-label intranet host and use punycode for international
hostnames. Submitting search terms sends them to DuckDuckGo. The local
start page makes no search requests as you type.

Up to 12 tabs share a temporary WebKit session. Photon does not save a
profile, restore tabs after quitting, manage downloads or offer extensions.
In normal mode WebKit handles links, redirects and forms. Start with
`./photon --confirm` to review requested addresses. Approval in that mode
starts a fresh visit and cannot carry a form body.

## Build from source

Use a clean x86-64 Linux checkout. Install Git, Bash, jq, pkg-config,
a C++17 toolchain, CMake 3.21 or newer and development files for GTK 4
and WebKitGTK 6.0 (2.44 or newer). The SDK build also needs Python 3.12+,
Pandoc and LLVM development files. See the [NIL build guide](https://github.com/exec-software/exec-nilf/blob/4f3bb3093936b3935f398b07b4f3ff52ba3da6a9/docs/getting-started/index.md).

From the Photon repository, point `NIL_SDK` at the matching flat SDK or
build the development SDK in a sibling directory.

```sh
git clone https://github.com/exec-software/exec-nilf.git ../photon-nilf
(
  cd ../photon-nilf
  git checkout --detach 4f3bb3093936b3935f398b07b4f3ff52ba3da6a9
  CMAKE_BUILD_PARALLEL_LEVEL=4 NIL_ENABLE_LLVM=ON NIL_RUN_TESTS=OFF ./scripts/build-sdk.sh
)
export NIL_SDK="$(cd ../photon-nilf/sdk && pwd -P)"
```

Then prepare the project and start Photon.

```sh
sh setup.sh --name photon
./photon deps
./photon build
./photon
```

`deps` checks out the [pinned sources](scripts/dependencies.sh) for
Dimension, NIL Web and NIL WebView and builds the Linux provider locally.
The build uses Dimension's staging command and NIL's project builder.
Build products and dependencies stay under the ignored Djinn directories.

```sh
./photon vm https://example.org/
./photon run --confirm https://example.org/
./photon package ../Photon-linux
```

Packaging requires a new directory. Keep its launcher, libraries, data
files and notices together.

## Verify a checkout

```sh
.execute/djinn.an inspect
.execute/djinn.an audit --config djinn.photon.nildata
./photon check
./photon smoke
```

`check` runs Reactor discovery, application contract checks and navigation
model tests. `smoke` includes those checks and drives the real GUI in both
execution modes. It requires Python 3, Xvfb, xauth and xdotool. The test
server listens only on loopback.

[Release gates](docs/roadmap.md) · [Linux host](docs/adr/0006-linux-browser.md) ·
[Navigation](docs/adr/0007-engine-navigation.md) · [Contributing](seed.md)

[MIT](license) · [Notices](notice.md) · [Contributors](contributors.md) ·
[Support Execute Software on Ko-fi](https://ko-fi.com/execsoftware)
