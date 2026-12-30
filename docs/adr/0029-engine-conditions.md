# 0029 · Check every branch and evaluate the selected path

Accepted for Linux development on 2026-12-29.

## Problem

A scripted panel can respond to a click but cannot decide which change
to make from its current state. Executing expressions from both branches
would read absent elements and perform work the page never requested.
Skipping text until the next brace would miss syntax errors, misread
strings and lose the scope captured by a listener.

## Decision

Use the same bounded parser twice. First check the entire program without
consulting the tree or changing bindings. Record each block's closing token
and declarations. Then evaluate the chosen path using the checked ranges.
Each entered block gets fresh binding cells, including uninitialized cells
for names declared later in that block. Listeners keep the cells visible
where they were registered. A click gets fresh callback locals.

Support braced `if`, `else if` and `else`, booleans, logical negation,
strict equality, integer ordering, short-circuit `&&` and `||`, and the
conditional expression. Keep both operands of logical expressions in
the grammar. Only the selected values can issue a DOM operation or raise
a runtime error. Limit control nesting to 16. Charge every branch against
the program's static statement limit and share the execution budget across
handlers on each click.

## Tradeoffs

Checking first adds a bounded parsing pass and a table of block metadata.
It catches invalid code before a script mutates the page and lets clicks
skip inactive blocks. Numeric coercions, loose equality, single-statement
arms, general functions and loops stay outside this subset. Scripting
remains an explicit option for trusted local documents.

## Verification

Check precedence and short-circuit values against an independent runtime.
Exercise syntax errors in skipped arms, failed lookups only on a taken
path, local shadowing, registration inside a branch, and repeated clicks
with fresh locals in the strict NIL VM and native Linux. Verify the same
behaviour in a packaged panel on a private display, including resize,
restart and a script-free load. Recheck the existing navigation and
worker tests.
