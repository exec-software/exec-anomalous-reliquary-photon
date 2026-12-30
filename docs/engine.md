# Photon page engine

Photon can render a local document in its own process using Ny and the
NIL Framework. The same display list drives a native window and a static
SVG. Both standalone paths run independently of WebView. A third path
draws that list in a workspace panel. The trusted controls and regular
websites still use WebKitGTK.

**Use trusted local files and development servers only.** The native
Linux engine confines document processing to a disposable worker. It
has no public web loader or site isolation. The VM is an unconfined
test reference. Scripts are off by default and always off in loopback
previews. The script interpreter has no host calls for networking, storage, files, clipboard,
windows, or browser commands. Unsupported programs stop the render.

## Try it

From a Photon checkout with Djinn, the NIL SDK, Rust 1.65+ and GNU binutils
set up, run these commands.
The first command builds only the engine and runs its tests. No WebView,
Dimension or NIL Web checkout is required.

```sh
./photon test-engine
./photon preview examples/spectrum.html
./photon preview --scripts --width 800 examples/spectrum.html
./photon render --scripts --width 420 examples/spectrum.html > spectrum.svg
```

The [sample](../examples/spectrum.html) uses percentages to draw bars.
Without scripts the last section shows the wavelength. With scripts,
Photon calculates a frequency and replaces the text before layout.

![Native Photon preview of seven wavelength bars and a calculated frequency](engine.png)

Resize the window to reflow. Use the wheel, arrow keys, Page Up, Page Down,
Home and End to scroll. Escape closes the preview. The Linux preview uses
NIL's X11/EGL canvas. DejaVu Sans regular and bold provide the reference
metrics. The canvas falls back to its default font if they are missing.
The headless `render` command needs no display. It sends one complete SVG
to standard output. Errors go to standard error with a nonzero exit.

## Workspace panels

With the full Linux dependencies installed, try
`./photon panel --scripts examples/spectrum.html`. The portable package
includes the same example at `./photon panel --scripts spectrum.html`.
Omit `--scripts` to see the original wavelength instead of the calculation.
Only the initial document gets this permission.

**Open HTML** or **Ctrl+Alt+O** adds a trusted local file with scripts off.
Use **Ctrl+T** to open a web panel and **Ctrl+Shift+S** to pair the two.
Resize a panel to reflow its page. Press **Ctrl+E** and search for
“local” to find documents across workspaces.

The shell reads a regular file of up to 64 KiB once. **Restart** or
**Ctrl+R** starts a fresh worker from that copy, even if the file changes.
To see an edit, open the file again. Home, navigating to a site, closing
the panel or replacing the session discards the copy. A saved layout
keeps its position as a Start page. The file path, its contents and
script permission stay out of the session.

The [broker](../code/linux/panels.rs) supervises a worker per document.
The [shell](../code/photon/document.ny) checks the generation, viewport
and drawing operations. The trusted [Lambda controls](../code/field.html)
draw the visible part on a canvas using solid rectangles and literal
text. The WebView never loads the local document. If a worker exits or
a reflow times out, only its panel needs restarting. If the broker itself
exits, web panels keep working and local documents need a new window.

## Button events

From a checkout, run `./photon panel --scripts examples/emission.html`.
In the portable directory use `./photon panel --scripts emission.html`.
Choose **+1 ms**, **−1 ms** or **Reset**. Try **Tab** and **Enter**,
then resize. The pulse length stays put while the bar adjusts to the new
width. **Ctrl+R** starts over at 4 ms.

![Photon after three clicks on the pulse-width control](emission.png)

A trusted file can register a click listener on a button. This example
uses a mutable binding in the enclosing script and creates a fresh local
on every click.

```html
<button id="advance">Advance</button>
<p id="reading">0</p>
<script>
  const reading = document.getElementById('reading');
  let count = 0;
  document.getElementById('advance').addEventListener('click', () => {
    count = count + 1;
    const label = 'Pulse ' + count;
    reading.textContent = label;
  });
</script>
```

The [interpreter](../code/photon/engine/javascript.ny) checks all branches
and handler bodies before running a script. On activation it runs the matching listeners
in order. Each script retains its own bindings. Updating text inside a
style element can change the cascade and layout. Neither a click nor a
resize reruns the startup scripts. An error during dispatch stops the
worker and discards all intermediate changes. Restart the panel to recover.

Only visible text inside enabled buttons becomes active, and only if
the button or one of its ancestors has a click listener.
The worker groups wrapped and styled fragments into one keyboard stop.
Each click refers to a document generation, layout revision, width and
group. A second press on the same frame is ignored while its replacement
is pending. A resize keeps the accepted mutation and redraws at the new
width. Script-free files and loopback pages cannot register handlers.
Standalone preview and SVG output show the initial rendering only.

## Click propagation

Run `./photon panel --scripts examples/relay.html` in a checkout or
`./photon panel --scripts relay.html` in the portable directory.
**Transmit** lights all three rows. **Absorb** stops the click before
it bubbles back to the panel. **Reset** has no listener of its own.
Press **Tab** and **Enter** to activate it through its parent.

![Relay showing all three phases after Transmit](relay.png)

One listener can handle a group of buttons. In this example the same
callback receives both clicks and reads the activated button's label.

```html
<div id="channel"><button>Blue</button><button>Green</button></div>
<p id="selection">Choose a channel</p>
<script>
  const selection = document.getElementById('selection');
  const channel = document.getElementById('channel');
  channel.addEventListener('click', e => {
    selection.textContent = e.target.textContent;
  });
</script>
```

A listener accepts `() => {}`, `e => {}` or `(e) => {}`. Pass a third
argument of `true` to listen during capture. Omit it or use `false` for
the return path. The argument must be a literal boolean.

| Property | Value during dispatch |
| --- | --- |
| `e.target` | The activated button, including when its label contains nested elements |
| `e.currentTarget` | The element whose listener is running |
| `e.eventPhase` | 1 during capture, 2 at the button, 3 during bubbling |
| `e.type` | `"click"` |
| `e.bubbles` | `true`, even if a listener stops this click |

Photon records the element path at the start of the click. Capture
runs from the outside inward. Both groups at the button see phase 2,
with capture listeners first. The return path runs outward. Each
group runs in registration order. Replacing an ancestor's text during
dispatch leaves the original path intact for that press.

Call `e.stopPropagation()` to finish the current group and skip later
groups. Call `e.stopImmediatePropagation()` to skip the rest of this
group too. Both calls let the current callback finish. Each property
read or stop call uses one DOM operation. A script can keep the target
element. The parameter itself is read-only and cannot be saved or
passed around. Only direct property reads and the two stop statements
are supported. There is no scripted dispatch or listener registration
inside a callback.

## Conditional scripts

Run `./photon panel --scripts examples/signal.html` from the checkout or
`./photon panel --scripts signal.html` from the portable directory.
Choose **Mute signal**, **Switch path** and **Restore signal**. The
recorder should light up only after the last step. Resize the panel to
keep your selection, or press **Ctrl+R** to restart on the detector.

![Optical switch showing the recorder live and detector on standby](signal.png)

The [switch](../examples/signal.html) keeps its routing state in the
document worker. A listener can use a selected DOM handle just like a
handle stored at startup. For example, given two output elements and a
button with the indicated IDs, this script alternates the active label.

```js
const a = document.getElementById('detector');
const b = document.getElementById('recorder');
let first = true;
document.getElementById('route').addEventListener('click', () => {
  first = !first;
  const active = first ? a : b;
  if (first) {
    b.textContent = 'Standby';
  } else {
    a.textContent = 'Standby';
  }
  active.textContent = 'Live';
});
```

Use braces for every arm of `if`, `else if` and `else`. The values
`false`, `0` and the empty string are false in a condition. Other
supported values, including element handles, are true. The operators
`&&` and `||` return the selected operand. The conditional expression
`test ? a : b` evaluates only the chosen expression. Use `===` and
`!==` to compare types and values or element identity. Ordering
operators accept integers only. Loose equality and implicit numeric
conversions are unsupported.

A block's `let` and `const` names hide outer names from the beginning
of the block. Reading one before its declaration runs fails. A listener
registered in a selected branch keeps those bindings after the block
ends. Declarations inside the callback start fresh on each click.
Syntax errors anywhere in the program stop it before its first DOM
write. Skipped paths consume the source and syntax budgets but do no
DOM work. A runtime error in a selected arm still stops the worker.

## Element classes

Run `./photon panel --scripts examples/prism.html` in a checkout or
`./photon panel --scripts prism.html` in the portable directory.
[Prism](../examples/prism.html) applies a filter by changing classes on
the spectrum bands. **Show all** appears when you choose a filter and
disappears when you reset it.

![Four bands pass the short-wave filter](prism.png)

A script can reuse CSS rules and keep the same elements and listeners.

```html
<style>.dim { color: #808080 }</style>
<p id="band">Violet</p>
<button id="filter">Filter</button>
<script>
  const band = document.getElementById('band');
  document.getElementById('filter').addEventListener('click', () => {
    const dim = band.classList.toggle('dim');
    band.textContent = dim ? 'Violet muted' : 'Violet';
  });
</script>
```

| Operation | Supported behavior |
| --- | --- |
| `el.className` | Read or assign the exact class string, including spacing and repeated names. A missing class reads as an empty string. |
| `el.classList.contains(name)` | Check a single case-sensitive token. An empty or whitespace-containing name returns false. |
| `el.classList.add(a, b)`, `el.classList.remove(a, b)` | Use one to eight string arguments as a statement. Validate them together before writing. |
| `el.classList.toggle(name, force)` | Set membership to a boolean, or invert it when the second argument is omitted. Return the resulting membership. |
| `el.classList.replace(old, next)` | Return false if the old name is absent. When both names exist, keep the earlier position and remove the duplicate. |

Call methods directly on the element's `classList`. A token used to
change a list must be nonempty and contain no ASCII whitespace. List
writes preserve order, remove duplicates and separate names with a
single space. A forced toggle that leaves membership unchanged and a
failed replacement preserve the raw attribute. Each property read,
write or method call costs one DOM operation, plus the cost of any
lookups or argument expressions.

Changing a class can hide an entire subtree with `display:none`. Its
buttons leave the next frame and keyboard order. Revealing them restores
their original listeners with new hit regions. A pending press from the
old frame stays invalid. See [ADR 0030](adr/0030-engine-classes.md).

## Loopback previews

The native Linux shell can follow text links on a trusted
server on this computer. Start the [color demo](../examples/loopback_demo.py)
from a checkout with the browser dependencies installed.

```sh
python3 examples/loopback_demo.py
```

![The Iris link opened in Photon with Back available](loopback.png)

The demo starts an in-memory server on an available loopback port,
opens Photon and stops when you close the window. Try **Ctrl+R** to
get a new color, then select **Iris**. Try **Back** and **Forward**.
Each visit requests a fresh response. Reload on a named swatch keeps its
color. Resizing the panel leaves the response number unchanged. The
demo requires Python 3. The native loader runs independently of Python.

To try a server you already run, substitute its port and path here.

```sh
./photon loopback 'http://127.0.0.1:8080/index.html'
```

The command starts a temporary window. The panel shows its origin.
Click underlined text or use **Tab** and **Enter**. A relative link
starts at the final response address after redirects. Root-relative paths,
query changes, dot segments and absolute URLs on that origin work.
Fragment-only links and unsupported targets stay inert. No link triggers
a request until you activate it.

The broker remembers at most 32 requested addresses for this panel.
Back and Forward revisit the requested address, including any redirects.
A new visit after Back drops the forward entries. A failed load can be
retried with Reload or left with Back. Home, navigation to a regular web
page, closing the panel and replacing the session cancel the request and
discard this history. Stop cancels the current attempt and keeps history.
A saved layout restores a Start page. Opening an address normally still
uses WebKitGTK. Avoid putting private data in a command-line URL because
your shell may record it.

### What the host accepts

- An ASCII HTTP URL up to 2,048 bytes with a literal `127.0.0.1` address
  and a port between 1024 and 65535. Use a simple path and optional
  query. Hostnames, credentials, fragments and ambiguous paths are
  rejected. There is no DNS lookup, proxy, cookie jar or profile access.
- The [host client](../code/linux/loopback.rs) checks each destination
  before connecting. It permits four redirects on the same origin and
  rejects loops, scheme-relative locations and changes of port. The five
  second deadline covers all hops and the complete response.
- HTTP/1.0 or 1.1 with status 200 and uncompressed `text/html`. The body
  must be UTF-8, with no embedded NUL and at most 65,536 bytes. The
  charset may be omitted or UTF-8. Content length, close-delimited bodies
  and plain HTTP/1.1 chunks work. Extensions, trailers and conflicting
  framing fail. The header block and chunk overhead are each limited
  to 16 KiB, with at most 64 headers and 4 KiB per line.
- The [broker](../code/linux/panels.rs) keeps the full URL. A fetch
  command carries only the generation and width. The broker accepts a
  complete body before starting its restricted renderer. The renderer
  receives HTML bytes with scripts off and no URL, connection or browser
  commands. There are no subresource requests.

### How a link reaches the network

The [worker](../code/photon/engine/links.ny) maps each text run to its
nearest anchor. Only a network layout may add a table of up to 256 runs
and 64 KiB of metadata inside the frame budget. The [navigation code](../code/linux/navigation.rs)
validates the table, resolves the references and removes the addresses.
The shell checks the remaining indices against the paint list. Consecutive
runs for the same destination share a keyboard stop. A click identifies
a document generation, width and checked run. Resizing or replacing the
document invalidates the old targets.

The host interface in [the HTTP client](../code/linux/loopback.rs) takes
one checked endpoint, a request and a shared deadline and cancellation
flag. It returns a byte stream to the bounded decoder. Linux uses TCP.
A scripted implementation exercises the same policy without opening a
socket. [The Anomalous delivery gate](https://github.com/exec-software/exec-anomalous/blob/e3b0e64b6f4c682c688a007e9667862237d03198/docs/adr/0351-the-gate-an-arrival-passes.md)
does not yet expose this operation to apps. A guest adapter still needs
an address-scoped grant and cancellation on revocation.

## Follow a document

1. [The entry point](../code/engine.ny) reads one bounded regular file.
   [HTML parsing](../code/photon/engine/html.ny) accepts UTF-8, handles
   quoted and unquoted attributes, comments, void elements, raw script and
   style text, a small named reference set and numeric character references.
   It implements a few implicit closes. Unsupported parsing contexts such
   as iframes, templates, SVG and MathML fail explicitly.
2. [The DOM](../code/photon/engine/dom.ny) gives every node an index
   scoped to that document. ID lookup follows tree order. Assigning
   `textContent` installs literal text and detaches the previous children.
   An existing reference to a detached subtree retains its identity.
3. [Page preparation](../code/photon/engine/page.ny) collects original
   inline programs after parsing when `--scripts` is present. It runs the
   captured sources in document order, skipping removed script elements.
   Text written into a script element cannot supply new executable code.
   An external classic script or a module fails in this mode. Data scripts
   and inline event attributes are inert.
4. [The interpreter](../code/photon/engine/javascript.ny) tokenizes and
   evaluates a subset of JavaScript. Each script has local bindings.
   Supported operations include initialized `let` and `const`, assignment,
   strings, booleans, [conditions](#conditional-scripts), parentheses,
   integer arithmetic, concatenation,
   `document.getElementById`, [element classes](#element-classes) and
   reading or replacing `textContent`.
   Separate statements with semicolons. Numeric results must be integers
   between −2,147,483,647 and 2,147,483,647. Division must be exact.
   [Button clicks](#button-events) support arrow blocks and a bounded
   [event parameter](#click-propagation). General functions, other events,
   loops, promises and arbitrary object access remain outside the subset.
5. [The CSS pass](../code/photon/engine/css.ny) combines defaults, style
   sheets in the document and inline styles. It supports single tag, class
   and ID selectors, comma lists, source order, inheritance, block, inline
   and hidden display, hex and selected named colors, font size and weight,
   uniform block margins and padding, and whole percentage block widths.
   Unsupported declarations are ignored. There is no external sheet or
   image loader.
6. [Layout](../code/photon/engine/layout.ny) groups inline fragments into
   words, computes line baselines and block rectangles, and orders the
   paint operations. Widths are constrained to the available content area.
   Font advances use an ASCII table and estimates for other characters.
   Complex text shaping, margin collapsing, floats, flex and grid are future
   work. Resizing reuses the prepared document without rerunning JavaScript.
7. [Canvas paint](../code/photon/engine/canvas.ny) draws boxes and glyphs
   directly. [SVG paint](../code/photon/engine/svg.ny) emits only static
   rectangles and text, with validated hex colors and escaped content.

The [HTML parsing model](https://html.spec.whatwg.org/multipage/parsing.html),
[DOM text content](https://dom.spec.whatwg.org/#dom-node-textcontent),
[ECMAScript expressions](https://tc39.es/ecma262/multipage/ecmascript-language-expressions.html)
and [CSS visual formatting model](https://www.w3.org/TR/CSS22/visuren.html)
are reference points for further work. This implementation covers a
small subset of those specifications.

## Resource limits

| Resource | Per render |
| --- | --- |
| HTML | 65,536 bytes, 4,096 tokens, 48 levels of elements |
| DOM | 1,024 nodes including detached nodes, 32 attributes per element, 128 KiB cumulative text |
| JavaScript | 8 inline programs, 8,192 source bytes combined |
| Each program | 1,024 tokens, 64 statements, 64 DOM operations, 16 nested conditions including `else if`, 24 expression levels, 8,192 bytes per string |
| Click listeners | 32 per document, up to 256 active text runs per layout |
| Each press | 64 statements and 64 DOM operations shared across listeners |
| Class values processed by scripts or selectors | 1,024 bytes, 64 tokens before deduplication |
| CSS | 16,384 bytes, 128 selectors, 131,072 class comparisons |
| Output | Width 160–2,048 px, height up to 8,192 px, 4,096 paint operations |

## Linux worker

The native `render` and `preview` commands use the same executable for the
host and a fresh child. The [Linux adapter](../code/linux/host.rs) clears
the child environment and attaches private input and output channels.
The [worker policy](../code/linux/sandbox.rs) closes inherited descriptors,
sets hard resource limits, disables privilege gain and installs a seccomp
allowlist. Only after the child confirms startup does it receive the
document bytes. It receives no file path. It cannot open files, create
sockets, execute programs or allocate executable pages. This route needs
x86-64 Linux with seccomp filters, `close_range` and `/proc/self/exe`.

The [worker](../code/photon/engine/worker.ny) prepares the document once.
Each requested width produces one [paint frame](../code/photon/engine/frame.ny).
The host checks its version, byte lengths, complete record count, colors,
dimensions, geometry, font limits and text before painting or emitting SVG.
Drawing operations are limited to text and solid rectangles. A network
layout can include the reference table above. A scripted file panel can
instead include grouped button indices. If layout fails at one
width, a resize can retry. If the worker fails or stalls during a request,
the command fails and reaps the child. Run the command again to start fresh.

| Worker limit | Budget |
| --- | --- |
| CPU time for the document | 8 seconds |
| Virtual address space | 384 MiB |
| Initial request including readiness, each resize or each click | 5 seconds |
| Total time waiting for active requests | 30 seconds |
| Frame body | 512 KiB including up to 128 KiB of text |
| All frame responses including line endings | 16 MiB |

Idle time between resizes does not consume the request time budget.
These limits cover the worker and its responses. The Linux host still
owns file input, fonts, display access and final painting. They share the
same kernel. Only the broker connects to the chosen loopback server.

## Verify

Run `./photon test-engine` for the model tests and the headless executable
checks. For real pixel, resize, scrolling and exit checks, run
`python3 -B tests/engine_preview.py` with Pillow, Xvfb, xauth and xdotool
installed. Run `python3 -B tests/engine_worker.py` to check the actual
worker limits, forced exit, stalled reflow, cleanup and a fresh preview.
Use `python3 -B tests/document_panels.py` for the native workspace,
script permission, resize and recovery next to a live loopback page.
Run `python3 -B tests/loopback_panels.py` to verify a same-origin
redirect, refusal before contacting a different port, script suppression,
cancellation, session privacy and reflow without another request.
Use `python3 -B tests/loopback_links.py` for real pointer and keyboard
navigation, folded panels, link reflow, history and cancellation.
Run `python3 -B tests/event_broker.py` for duplicate and stale input,
concurrent resizing and failure after a mutation. Run
`python3 -B tests/event_panels.py` for the mouse, keyboard, disabled
controls, visible counter, worker identity and restart.
Use `python3 -B tests/condition_panels.py` to check the optical switch,
muted routing, resize and restart. With Node.js installed, the optional
`python3 -B tests/engine_reference.py --vm` compares rendered text from
the native engine and strict VM with Node's evaluation of the same local
fixtures. This checks the supported subset, including short-circuit
results and block scope. It does not measure full JavaScript conformance.
Use `python3 -B tests/class_panels.py` to exercise the Prism filters.
The optional `python3 -B tests/class_reference.py --vm` compares class
attributes and return values against an ephemeral WebKitGTK document
under Xvfb. It requires PyGObject and GTK 4 and WebKit 6.0 introspection
data. All fixture source is local. The comparison includes raw attribute
spelling before the renderer collapses whitespace.

Run `python3 -B tests/relay_panels.py` to check capture, stopping and
delegated reset through the live Linux controls. With the same WebKitGTK
dependencies, `python3 -B tests/propagation_reference.py --vm` compares
listener order, phase, target, stop behavior and detachment across the
worker, the strict VM and a reference browser.

These Python tests accept `--package DIR` for an extracted portable
build. See [ADR 0022](adr/0022-page-engine.md), [ADR 0024](adr/0024-linux-page-worker.md),
[ADR 0025](adr/0025-local-document-panels.md), [ADR 0026](adr/0026-loopback-engine.md),
[ADR 0027](adr/0027-engine-links.md), [ADR 0028](adr/0028-engine-events.md),
[ADR 0029](adr/0029-engine-conditions.md), [ADR 0030](adr/0030-engine-classes.md),
[ADR 0031](adr/0031-engine-propagation.md) and
[the integration gates](roadmap.md#photon-page-engine).
