# Photon page engine

Photon can render a local document in its own process using Ny and the
NIL Framework. The same display list drives a native window and a static
SVG. Neither path loads the WebView provider. Regular browsing still uses
WebKitGTK.

**Use trusted local files only.** The engine is experimental. It has no
OS sandbox or site isolation. Scripts are off by default. The script
interpreter has no host calls for networking, storage, files, clipboard,
windows, or browser commands. Unsupported programs stop the render.

## Try it

From a Photon checkout with Djinn and the NIL SDK set up, run these commands.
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
   strings, parentheses, integer arithmetic, concatenation,
   `document.getElementById` and reading or replacing `textContent`.
   Separate statements with semicolons. Numeric results must be integers
   between −2,147,483,647 and 2,147,483,647. Division must be exact.
   Functions, loops, promises, event handlers and general object access
   are outside the subset.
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
| Each program | 1,024 tokens, 64 statements, 64 DOM operations, 24 expression levels, 8,192 bytes per string |
| CSS | 16,384 bytes, 128 selectors, 131,072 class comparisons |
| Output | Width 160–2,048 px, height up to 8,192 px, 4,096 paint operations |

These limits bound individual kinds of work. They do not impose a total
process memory or wall-clock limit.

## Verify

Run `./photon test-engine` for the model tests and the headless executable
checks. For real pixel, resize, scrolling and exit checks, run
`python3 -B tests/engine_preview.py` with Pillow, Xvfb, xauth and xdotool
installed. Both Python tests accept `--package DIR` for an extracted
portable build. See [ADR 0022](adr/0022-page-engine.md) and
[the integration gates](roadmap.md#photon-page-engine).
