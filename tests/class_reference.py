#!/usr/bin/env python3
# Copyright (C) MMVIII - MMXXVI Execute Software. All rights reserved.
# SPDX-License-Identifier: MIT
"""Compare local classList fixtures with ephemeral WebKitGTK under private Xvfb."""
from argparse import ArgumentParser
from dataclasses import dataclass
from html import escape
import json
import os
from pathlib import Path
import re
from shutil import which
import subprocess
import sys
from tempfile import TemporaryDirectory
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / ".execute/djinn-void/engine"
SDK = ROOT / ".execute/djinn-runtime/nil-sdk/bin"


def literal(value):
    return json.dumps(value, ensure_ascii=False)


@dataclass(frozen=True)
class Case:
    start: str | None
    actions: str
    result: str = "true"
    attribute: bool = False

    def markup(self, i):
        attr = f' class="{escape(self.start, quote=True)}"' if self.attribute else ''
        return f'<div id="item{i}"{attr}></div>'

    def script(self, i):
        item = f'item{i}'
        write = '' if self.start is None or self.attribute else f'{item}.className = {literal(self.start)};'
        return (f'const {item} = document.getElementById("{item}"); {write}'
                + self.actions.replace('@', item)
                + f'const value{i} = ' + self.result.replace('@', item) + ';')


def cases():
    # Both missing and present-but-empty class attributes are intentional.
    seeds = [None, "", "a", "b", "a b", "b a", "a B c b", "  a   b c d a ",
             "\t a\nb\tA\t a ", "a\rb\rc", "  \t\n ", "a\u00a0b π τ",
             "a-b a_b blue.green A", "z y x b a c a b z", "a a a a", "A a Ä ä π"]
    for raw in seeds:
        yield Case(raw, "", "@.className")
        for word in ["a", "A", "b", "z", "π", "a\u00a0b", "a b", "", "\t"]:
            yield Case(raw, "", f"@.classList.contains({literal(word)})")
        for word in ["a", "b", "z", "π"]:
            for force in ["", ",true", ",false"]:
                yield Case(raw, "", f"@.classList.toggle({literal(word)}{force})")
        for old, new in [('a', 'b'), ('b', 'a'), ('a', 'c'), ('c', 'a'),
                         ('z', 'a'), ('a', 'a'), ('A', 'Ä'), ('π', 'τ')]:
            yield Case(raw, "", f"@.classList.replace({literal(old)},{literal(new)})")
        for args in ["'a'", "'z'", "'a','b','a'", "'A','π','b','a','x','x','y','z'"]:
            for method in ["add", "remove"]:
                yield Case(raw, f"@.classList.{method}({args});")
        yield Case(raw, "@.classList.toggle('a');@.classList.replace('b','x');", "@.classList.contains('a')")
        yield Case(raw, "@.classList.add('a','a');@.className='  B   B ';", "@.classList.contains('a')")
        yield Case(raw, "@.classList.remove('x');", "false && @.classList.toggle('a')")
        yield Case(raw, "", "true || @.classList.toggle('a')")
        yield Case(raw, "", "@.classList.toggle('a',!@.classList.contains('b'))")
    for raw in ["  a   b c d a ", "a\tb a", "a a b π", "a\u00a0b π τ"]:
        yield Case(raw, "", "@.className", True)
        yield Case(raw, "", "@.classList.contains('a')", True)
        yield Case(raw, "@.classList.add('b');", "@.classList.contains('b')", True)
    for n in range(1, 9):
        args = ','.join(literal(f't{j}') for j in range(n))
        yield Case("a t2 t4 t2", f"@.classList.add({args});", "@.classList.contains('t0')")
        yield Case("a t0 t1 t2 t3 t4 t5 t6 t7", f"@.classList.remove({args});", "@.classList.contains('t7')")


def webkit():
    # This child builds its own fixtures. It accepts no URLs or scripts.
    fixture = list(cases())
    markup = ''.join(item.markup(i) for i, item in enumerate(fixture))
    programs = ['const results=[];']
    for i, item in enumerate(fixture):
        programs.append('{' + item.script(i) + f'results.push([value{i},item{i}.className]);' + '}')
    programs.append('JSON.stringify(results)')
    evaluate_webkit(markup, '\n'.join(programs))


def evaluate_webkit(markup, program):
    import gi
    gi.require_version("Gtk", "4.0")
    gi.require_version("WebKit", "6.0")
    from gi.repository import GLib, Gtk, WebKit
    Gtk.init()
    loop = GLib.MainLoop()
    session = WebKit.NetworkSession.new_ephemeral()
    view = WebKit.WebView(network_session=session)
    answers = []

    def evaluated(view, response, unused):
        try:
            answers.append(view.evaluate_javascript_finish(response).to_string())
        finally:
            loop.quit()

    def loaded(view, status):
        if status == WebKit.LoadEvent.FINISHED:
            view.evaluate_javascript(program, -1, None, None, None, evaluated, None)

    view.connect("load-changed", loaded)
    view.load_html('<!doctype html><meta http-equiv="Content-Security-Policy" content="default-src \'none\'"><body>'
                   + markup + '</body>', None)
    GLib.timeout_add_seconds(28, loop.quit)
    loop.run()
    if len(answers) != 1:
        raise RuntimeError("Failed to read the WebKit fixture")
    print("DOM_REF=" + answers[0])


def browser_reference(folder, env, runner=__file__):
    run = env.copy()
    run.update(XDG_RUNTIME_DIR=str(folder / 'runtime'), XDG_CACHE_HOME=str(folder / 'cache'),
               XDG_DATA_HOME=str(folder / 'data'), XDG_CONFIG_HOME=str(folder / 'config'),
               GDK_BACKEND='x11', GTK_A11Y='none', GSK_RENDERER='cairo', GTK_USE_PORTAL='0',
               GSETTINGS_BACKEND='memory')
    for name in ('runtime', 'cache', 'data', 'config'):
        (folder / name).mkdir(mode=0o700)
    xvfb = which("xvfb-run", path=run["PATH"])
    if not xvfb:
        raise RuntimeError("Missing xvfb-run on PATH")
    reply = subprocess.run([xvfb, "-a", "-s", "-screen 0 960x600x24 -nolisten tcp",
                            sys.executable, "-B", str(Path(runner).resolve()), "--webkit-child"],
                           env=run, cwd=folder, capture_output=True, timeout=45)
    if reply.returncode:
        raise RuntimeError(reply.stderr.decode(errors='replace'))
    rows = [s.removeprefix(b"DOM_REF=") for s in reply.stdout.splitlines() if s.startswith(b"DOM_REF=")]
    if len(rows) != 1:
        raise AssertionError(f"WebKit result missing {reply.stdout[:450]!r}")
    return json.loads(rows[0])


def photon_batch(batch):
    markup, code = [], ['let report = "";']
    markers = []
    for i, (item, pair) in enumerate(batch):
        value, raw = pair
        markup.append(item.markup(i))
        code.append(item.script(i))
        # Compare strings inside JavaScript *before* HTML whitespace folding.
        # Also check inequality to a collapsed spelling whenever it differs.
        collapsed = re.sub('[ \t\r\n]+', ' ', raw).strip(' ')
        checks = [f'item{i}.className === {literal(raw)}', f'value{i} === {literal(value)}']
        if raw != collapsed:
            checks.append(f'item{i}.className !== {literal(collapsed)}')
        code.append('report = report + (' + ' && '.join(checks) + ' ? "Y" : "N");')
        markers.append('Y')
    code.append('document.getElementById("summary").textContent = report;')
    script = '\n'.join(code)
    assert script.count(';') <= 64 and len(script.encode()) <= 8192
    page = '<!doctype html><body><div id="summary"></div>' + ''.join(markup) + '<script>' + script + '</script></body>'
    return page, ''.join(markers)


def check(route, entry, pairs, folder, env):
    failures = 0
    for j in range(0, len(pairs), 10):
        batch = pairs[j:j+10]
        contents, wanted = photon_batch(batch)
        (folder / 'page.html').write_text(contents, encoding='utf-8')
        reply = subprocess.run([*entry, 'render', '--scripts', '--width', '2048', 'page.html'],
                               cwd=folder, env=env, capture_output=True, timeout=45)
        if reply.returncode:
            raise AssertionError(f"{route} refused batch {j // 10}, fixtures {j} to {j + len(batch) - 1}\n"
                                 f"{reply.stderr.decode(errors='replace')[:300]}\n{contents[:2900]}")
        root = ElementTree.fromstring(reply.stdout)
        actual = ''.join(n.text or '' for n in root.iter('{http://www.w3.org/2000/svg}text'))
        if len(actual) != len(wanted):
            raise AssertionError(f"{route} batch {j // 10} expected {wanted!r} but got {actual!r}")
        for i, marker in enumerate(actual):
            if marker != 'Y':
                if failures < 12:
                    print(f"{route} mismatch {j+i}: {batch[i][0]!r}, WebKit {batch[i][1]!r}", flush=True)
                failures += 1
    if failures:
        raise AssertionError(f"{route} had {failures} mismatches out of {len(pairs)}")
    print(f"{route} matched WebKitGTK for all {len(pairs)} fixtures.", flush=True)


def main():
    args = ArgumentParser(description=__doc__)
    args.add_argument('--package', type=Path, help='test an extracted Photon directory')
    args.add_argument('--vm', action='store_true', help='also compare the local strict VM build')
    args.add_argument('--webkit-child', action='store_true', help='internal WebKit fixture runner')
    opts = args.parse_args()
    if opts.webkit_child:
        webkit()
        return
    samples = list(cases())
    with TemporaryDirectory(prefix="photon-dom-") as tmp:
        folder = Path(tmp)
        env = {"HOME": tmp, "PATH": os.environ.get("PATH", os.defpath), "LANG": "C.UTF-8"}
        results = browser_reference(folder, env)
        assert len(samples) == len(results) and all(isinstance(raw, str) for _, raw in results)
        pairs = list(zip(samples, results))
        raw_cases = sum(re.sub('[ \t\r\n]+', ' ', raw).strip(' ') != raw for _, raw in results)
        print(f"Ephemeral WebKitGTK returned {len(pairs)} fixtures, {raw_cases} with significant raw whitespace.", flush=True)
        engine = opts.package / 'lib/engine' if opts.package else BUILD / 'engine.native'
        check('native', [engine.resolve(strict=True)], pairs, folder, env)
        if opts.vm:
            vm = Path(os.environ.get("NIL_SDK", SDK)) / 'nilinterpreter'
            check('strict VM', [vm.resolve(strict=True), '--no-ai', '--strict-bounds', BUILD / 'engine.nil', '--'],
                  pairs, folder, env)


if __name__ == '__main__':
    main()
