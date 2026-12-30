#!/usr/bin/env python3
# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
"""Compare the rendered results of local JavaScript fixtures with Node.js."""
from argparse import ArgumentParser
from dataclasses import dataclass
from itertools import product
import json
import os
from pathlib import Path
import re
from shutil import which
import subprocess
from tempfile import TemporaryDirectory
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / '.execute/djinn-void/engine'
SDK = ROOT / '.execute/djinn-runtime/nil-sdk/bin'
BASELINE = ['2 + 3 * 4', '(2 + 3) * 4', '10 - 3 - 2', '-11 % 4', "''", "'a' + 4 + 3",
            "1 + 2 + 'b'", "'λ' + 5 * 8", "out.textContent"]
FIXED = [
    'true', 'false', '!true', '!!false', '!0', '!-7', "!'0'", "!!''", '!!out',
    '2 * 3 + 4 < 11 === true', '5 + 3 * -2 <= 6 - 7', '!false === !0',
    '1 > 2 !== 7 < 8', '8 / 4 + 3 >= 1 + 2 * 2', '4 === 4 === true',
    'false || true && false', 'true || false && false', 'false && true || true',
    "0 || 'A' && 'B'", "1 && 0 || 'C'", "'t' || 2 && 3", "('t' || 2) && 3",
    "'' || ('A' && 'B')", "('z' && 4) === 4", "(0 && 8) === false",
    "('' && 9) === ''", "(1 || false) === true", "(!0 && '3') === 3",
    'out === document.getElementById("out")', 'out !== document.getElementById("two")',
    'out === 1', "out !== 'seed'", 'out && 7', '(false || out) === out',
    "out ? 'live' : 'dead'", "out.textContent === 'seed' ? 1 : 0",
    "'φ' === 'φ'", "'A' + 1 === 'A1'", "'v' + true", "false + 'z'",
    "1 + 2 * 3 > 6 ? 'a' : 'b'", '0 || 1 ? 2 : 3', '1 && 0 ? 2 : 3',
    'true ? 1 : false ? 2 : 3', 'false ? 1 : true ? 2 : 3', 'false ? 1 : false ? 2 : 3',
    'true ? false ? 1 : 2 : 3', 'false ? true ? 1 : 2 : 3',
    "(false ? 3 : 0) || (true ? 'q' : 3)", "'A' + (false ? 'B' : 'C') + 'D'",
    'false && missing', 'true || missing', '0 && (1 / 0)', "'ok' || (2147483647 + 1)",
    'true ? 7 : missing', 'false ? missing : 9', 'true ? 7 : 1 / 0',
    '0 && missing || 3', '7 || missing && missing', '(1 || missing) && 3',
    "true ? 'x' : document.getElementById('gone').textContent",
    "false && document.getElementById('gone').textContent",
    "false ? 1 : true ? 2 : missing", "true ? false ? missing : 3 : missing",
    "true ? 'lhs' : 0 || missing", 'false ? 2 : 1 && 8',
    "true /* === */ && !false ? 3 : 9", "'?' !== ':' && '===' !== '!'",
]


def expressions():
    atoms = ['false', 'true', '0', '1', '-1', "''", "'0'", "'x'"]
    yield from FIXED
    for left, op, right in product(atoms, ['===', '!==', '&&', '||'], atoms):
        yield f'{left} {op} {right}'
    for a, op, b in product([-7, 0, 2, 9], ['<', '<=', '>', '>='], [-7, 0, 2, 9]):
        yield f'{a} {op} {b}'
    for a, b, c in product([-2, 0, 3], repeat=3):
        yield f'{a} + 2 * {b} <= {c} && {a} !== {b} || {c}'
        yield f'{a} > {b} ? {a} : {b} > {c} ? {b} : {c}'
        yield f'{a} && {b} || {c} ? {a} + {b} * 2 : {c} - {a}'


def program_cases():
    yield ('let x = 3; if (true) { let x = 4; r = x; } else { r = missing; } r = r * 10 + x;')
    yield ('let x = 3; if (false) { r = x; let x = 7; } else { const x = 5; r = x; } r = r * 10 + x;')
    yield ('let x = 2; if (x) { let x = 5; if (x > 2) { x = x + 1; } r = x; } r = r + x;')
    yield ('let x = 2; if (true) { if (x) { let x = 4; x = x + 3; } x = x + 5; } r = x;')
    yield ('if (false) { r = missing; } else if (true) { r = 1; } else if (missing) { r = 2; }')
    yield ("if (false) { out.textContent = 'bad'; } if (true) { r = out.textContent; }")
    yield ("if (true) { const x = 'a'; r = x; } if (true) { const x = 'b'; r = r + x; }")
    yield ('if (true) {} else { r = missing; } if (false) { r = missing; }')
    yield ('if (false) { if (missing) { r = 99; } } else { r = 1; }')
    yield ("if (false) { r = 1; } else { if (true) { r = 'a'; } else { r = 2; } }")
    for val in ['false', 'true', "''", "'0'", '-1', '0', '3', 'out']:
        yield f"if ({val}) {{ r = 'yes'; }} else {{ r = 'no'; }}"
    for i in range(-6, 7):
        yield (f"let x = {i}; if (x < -2) {{ r = 'lo'; }} else if (x < 0) {{ r = 'neg'; }}"
               " else if (x === 0) { r = 'zero'; } else if (x < 4) { r = 'mid'; } else { r = 'hi'; }")


def groups(items, limit):
    return [items[i:i + limit] for i in range(0, len(items), limit)]


@dataclass
class Batch:
    name: str
    cases: list[str]
    script: str


def batch(name, cases, statements=False):
    lines = ["const out = document.getElementById('out');", "let text = '';"]
    for i, expression in enumerate(cases):
        if statements:
            # Independent binding names let us batch multiple statements in one script.
            lines.append(f'let r{i} = 0;')
            lines.append(re.sub(r'\b([xr])\b', rf'\g<1>{i}', expression))
            expression = f'r{i}'
        lines.append(f"text = text + '|' + ({expression});")
    lines.append("out.textContent = text + '|';")
    script = '\n'.join(lines)
    # This deliberately overcounts punctuation in the fixed source.
    tokens = re.findall(r"\w+|[^\s\w]", script)
    if len(tokens) > 1024 or len(script.encode()) > 8192 or script.count(';') + script.count('if (') > 64:
        raise AssertionError(f'Batch exceeds default bounds: {name}')
    return Batch(name, cases, script)


def batches():
    yield batch('arithmetic control', BASELINE)
    for i, part in enumerate(groups(list(dict.fromkeys(expressions())), 20)):
        yield batch(f'expressions {i+1}', part)
    for i, part in enumerate(groups(list(program_cases()), 4)):
        yield batch(f'branches {i+1}', part, True)


def reference(node, data, folder, env):
    # A new pair of element identities per program. The JS itself is passed as
    # source to Node, without building a parser or evaluator in the test.
    src = ["'use strict';"]
    for item in data:
        src.extend(["{const elems = {out: {textContent:'seed'}, two: {textContent:''}};",
                    "const document = {getElementById(id) {return elems[id] ?? null;}};",
                    item.script, "console.log(JSON.stringify(elems.out.textContent));}"])
    result = subprocess.run([node, '-'], input='\n'.join(src), text=True, env=env, cwd=folder,
                            stdout=subprocess.PIPE, check=True, timeout=20)
    result = [json.loads(line) for line in result.stdout.splitlines()]
    if len(result) != len(data):
        raise AssertionError('Missing Node reference outputs')
    for item, expected in zip(data, result):
        if expected.count('|') != len(item.cases) + 1 or any(ch.isspace() for ch in expected):
            raise AssertionError((item.name, expected))
    return result


def render(label, command, item, wanted, folder, env):
    page = folder / 'comparison.html'
    page.write_text('<!doctype html><body><div id="out">seed</div><div id="two"></div><script>\n'
                    + item.script + '\n</script></body>', encoding='utf-8')
    reply = subprocess.run([*command, 'render', '--scripts', '--width', '2048', page.name],
                           capture_output=True, env=env, cwd=folder, timeout=40)
    if reply.returncode:
        raise AssertionError(f'{label} refused {item.name} (exit {reply.returncode})\n'
                             f'{reply.stderr[:600].decode(errors="replace")}\n{item.script}')
    svg = ET.fromstring(reply.stdout)
    got = ''.join(node.text or '' for node in svg.iter('{http://www.w3.org/2000/svg}text'))
    if got != wanted:
        left, right = got.split('|')[1:-1], wanted.split('|')[1:-1]
        for case, seen, expected in zip(item.cases, left, right):
            if seen != expected:
                raise AssertionError(f'{label} {item.name}: {case}\nPhoton {seen!r}, Node {expected!r}')
        raise AssertionError(f'{label} {item.name}: Photon {got!r}, Node {wanted!r}')


def main():
    args = ArgumentParser(description=__doc__)
    args.add_argument('--package', type=Path, help='test a packaged Photon directory instead of the build')
    args.add_argument('--vm', action='store_true', help='also test the current strict VM build')
    opts = args.parse_args()
    node = which('node')
    if node is None:
        args.error('This optional comparison requires Node.js on PATH.')
    engine = opts.package / 'lib/engine' if opts.package else BUILD / 'engine.native'
    routes = [('native', [engine.resolve(strict=True)])]
    if opts.vm:
        sdk = Path(os.environ.get('NIL_SDK', SDK))
        routes.append(('strict VM', [sdk.resolve() / 'nilinterpreter', '--no-ai', '--strict-bounds',
                                     BUILD / 'engine.nil', '--']))
    data = list(batches())
    with TemporaryDirectory(prefix='photon-js-') as tmp:
        folder = Path(tmp)
        env = {'HOME': tmp, 'PATH': '/usr/bin:/bin', 'LANG': 'C.UTF-8'}
        expected = reference(node, data, folder, env)
        print(f'Node reference complete for {sum(len(x.cases) for x in data)} cases in {len(data)} batches.', flush=True)
        for label, command in routes:
            for item, wanted in zip(data, expected):
                render(label, command, item, wanted, folder, env)
            print(f'Photon {label} matched Node for {sum(len(x.cases) for x in data)} cases in {len(data)} batches.', flush=True)


if __name__ == '__main__':
    main()
