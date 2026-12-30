#!/usr/bin/env python3
# Copyright (C) MMVIII - MMXXVI Execute Software. All rights reserved.
# SPDX-License-Identifier: MIT
"""Compare a Photon worker's click traces with local clicks in ephemeral WebKitGTK."""
from argparse import ArgumentParser
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from class_reference import browser_reference, evaluate_webkit
from engine import BUILD, routes


# Two listeners per visit. Register out of path order, including ordinary
# listeners on the button before its capture listeners.
VISITS = ('outer', 'inner', 'button', 'button', 'inner', 'outer')


def listeners(visit=-1, action=''):
    for i in (5, 3, 1, 4, 2, 0):
        node = VISITS[i]
        for second in (False, True):
            label = 'abcdef'[i] if second else 'ABCDEF'[i]
            parameter = 'e' if second else '(e)'
            option = ',true' if i < 3 else (',false' if second else '')
            extra = action if i == visit and not second else ''
            yield (f"{node}.addEventListener('click',{parameter}=>{{"
                   f"out.textContent=out.textContent+'{label}'+e.eventPhase"
                   f"+(e.target===button && e.currentTarget==={node}?'':'?');"
                   f"{extra}}}{option});")


def cases():
    yield "full path", ''.join(listeners()), 2
    for i in range(len(VISITS)):
        for method in ('stopPropagation', 'stopImmediatePropagation'):
            yield f"{method} at {i}", ''.join(listeners(i, f'e.{method}();')), 1
        # Removing inner and its button must leave the original path intact.
        yield f"detach at {i}", ''.join(listeners(i, "outer.textContent='gone';")), 1
    for capture in ('', ',false', ',true'):
        yield 'delegate' + capture, f"""
            const event = 'after';
            outer.addEventListener('click', event => {{
                out.textContent = out.textContent + event.type + event.bubbles + event.eventPhase
                    + (event.target === button && event.currentTarget === outer);
            }}{capture});
            outer.addEventListener('click', () => {{ out.textContent = out.textContent + event; }});
        """, 2
    yield 'capture alone', """
        out.addEventListener('click', () => { out.textContent = 'unrelated'; });
        outer.addEventListener('click', e => {
            e.currentTarget.classList.toggle('on');
            e.target.textContent = e.currentTarget.classList.contains('on') ? 'On' : 'Off';
            out.textContent = out.textContent + e.target.textContent;
        }, true);
    """, 2
    yield 'nested parameter shadow', """
        outer.addEventListener('click', e => {
            if (e.bubbles) {
                const before = true ? 'ok' : e;
                if (false) { out.textContent = e; }
                const e = 1;
                out.textContent = out.textContent + before + e;
            }
            out.textContent = out.textContent + e.eventPhase;
        });
    """, 2
    yield 'stop only once', """
        let first = true;
        inner.addEventListener('click', (e) => {
            if (first) { first = false; e.stopImmediatePropagation(); }
            out.textContent = out.textContent + 'inner';
        }, true);
        inner.addEventListener('click', () => { out.textContent = out.textContent + 'again'; }, true);
        outer.addEventListener('click', () => { out.textContent = out.textContent + 'outer'; });
    """, 2


def fixture(i, body):
    markup = (f'<div id="outer{i}"><div id="inner{i}"><button id="button{i}">Go</button></div></div>'
              f'<p id="out{i}">start</p>')
    script = ''.join(f"const {node}=document.getElementById('{node}{i}');"
                     for node in ('outer', 'inner', 'button', 'out'))
    return markup, script + body


def webkit():
    pages, program = [], ["const results=[]; window.addEventListener('error', () => results.push('error'));"]
    for i, (_, body, clicks) in enumerate(cases()):
        markup, script = fixture(i, body)
        pages.append(markup)
        trace = "button.click(); results.push(out.textContent);"
        program.append('{' + script + trace * clicks + '}')
    program.append('JSON.stringify(results)')
    evaluate_webkit(''.join(pages), '\n'.join(program))


def check(route, command, expected, folder):
    answers = iter(expected)
    samples = list(cases())
    for i, (name, body, clicks) in enumerate(samples):
        markup, script = fixture(i, body)
        page = (markup + '<script>' + script + '</script>').encode()
        # The only button is paint index 0. Each click consumes its revision.
        commands = 'events 2048\n' + ''.join(f'click 2048 {n + 1} 0\n' for n in range(clicks))
        run = subprocess.run([*command, '--worker', str(len(page)), '1', str(os.getpid())],
                             cwd=folder, env={}, input=page + b'\n' + commands.encode(),
                             capture_output=True, timeout=30)
        rows = run.stdout.removeprefix(b'R1\n').splitlines()
        if run.returncode or len(rows) != 1 + clicks or not rows[0].startswith(b'B1|1|1|0|0|P1|'):
            raise AssertionError(f"{route} refused {name}: {run.stdout[:250]!r} {run.stderr[:250]!r}")
        for index, row in enumerate(rows[1:], 1):
            # The final text run holds the ASCII trace, outside the mutated subtree.
            wanted = next(answers)
            if not row.endswith(f'|{len(wanted)}|{wanted}|'.encode()):
                raise AssertionError(f"{route} {name}, click {index} expected {wanted!r}, got {row[-200:]!r}")
    print(f"{route} matched WebKitGTK for {len(expected)} clicks across {len(samples)} fixtures.", flush=True)


def main():
    args = ArgumentParser(description=__doc__)
    args.add_argument('--package', type=Path, help='test an extracted Photon directory')
    args.add_argument('--vm', action='store_true', help='also compare the local strict VM build')
    args.add_argument('--webkit-child', action='store_true', help='internal WebKit fixture runner')
    opts = args.parse_args()
    if opts.webkit_child:
        webkit()
        return
    with TemporaryDirectory(prefix='photon-click-') as tmp:
        folder = Path(tmp)
        env = {'HOME': tmp, 'PATH': os.environ.get('PATH', os.defpath), 'LANG': 'C.UTF-8'}
        expected = browser_reference(folder, env, __file__)
        if len(expected) != sum(n for _, _, n in cases()) or any(
                not trace.startswith('start') or '?' in trace or trace == 'start' for trace in expected):
            raise AssertionError(f"Invalid WebKit traces {expected!r}")
        engine = opts.package / 'lib/engine' if opts.package else BUILD / 'engine.native'
        check('native', [engine.resolve(strict=True)], expected, folder)
        if opts.vm:
            check('strict VM', dict(routes(None))['VM'], expected, folder)


if __name__ == '__main__':
    main()
