# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon_model_tests

import nil.std.core
import nil.std.io
import nil.std.text
import photon.address
import photon.history

fn expect(ok: bool, description: text) -> bool
  if not ok then write_error("FAILED " + description + "\n") end if
  return ok
end fn

fn resolves(raw: text, expected: text) -> bool
  let result = resolve_input(raw)
  if not expect(result.unwrap_or("") == expected, "omnibox input " + raw) then return false end if
  return expect(web_address(expected).unwrap_or("") == expected, "page request " + expected)
end fn

fn addresses() -> bool
  if not resolves("  example.org  ", "https://example.org") then return false end if
  if not resolves("photons", "https://html.duckduckgo.com/html/?q=photons") then return false end if
  if not resolves("http://intranet", "http://intranet") then return false end if
  if not resolves("Example.org:8443/a?b=c#d", "https://Example.org:8443/a?b=c#d") then return false end if
  if not resolves("HTTP://example.org/a%20b", "http://example.org/a%20b") then return false end if
  if not resolves("https://example.org/π%DE%ad", "https://example.org/π%DE%ad") then return false end if
  if not resolves("https://localhost", "https://localhost") then return false end if
  if not resolves("localhost:8080/path", "http://localhost:8080/path") then return false end if
  if not resolves("localhost.example.org", "https://localhost.example.org") then return false end if
  if not resolves("127.0.0.1:8080", "http://127.0.0.1:8080") then return false end if
  if not resolves("[::1]:9000/", "http://[::1]:9000/") then return false end if
  if not resolves("[2001:db8::1]/π", "https://[2001:db8::1]/π") then return false end if
  if not resolves("example.org/a@b?to=http://x", "https://example.org/a@b?to=http://x") then return false end if
  if not resolves("ny & C++ #1", "https://html.duckduckgo.com/html/?q=ny%20%26%20C%2b%2b%20%231") then return false end if
  if not resolves("π 100%?", "https://html.duckduckgo.com/html/?q=π%20100%25%3f") then return false end if
  return true
end fn

fn refusals() -> bool
  let userinfo_separator = "@"
  let rejected: array<text> = [
    "", "   ", "http://", "https:///path", "//example.org", "http:example.org",
    "file:///tmp/index", "data:text/plain,hello", "javascript:123", "JaVaScRiPt:alert(1)",
    "about:blank", "mailto:someone", "ftp://example.org", "javascript: void 0",
    "bad\ninput", "\thttps://example.org", "https://example.org/path\r", "bad\\host",
    "https://" + userinfo_separator + "example.org", "https://" + "name" + userinfo_separator + "example.org",
    "https://example.org:65536", "example.org:0", "localhost:", "example.org:wrong",
    "https://bad host", "http://example.org/a b", "https://example.org/abc%2",
    "https://example.org/%a0%", "https://example.org/%dE%ZZ",
    "https://example.org/π" + from_byte(127), "https://example.org/" + from_bytes([194 as u8, 159 as u8]),
    "https://example.org/a<b", "https://example.org/a>b", "https://example.org/a\"b",
    "https://example.org/%xx", "https://-host.org", "two..dots", "https://a.b-/",
    "httPs://[::1", "[1:2:3]", "[12345::]", "[1::2::3]", "[::1]tail", "https://[]/",
    "1.2.3.444", "127.0.0.01", "http://127.1", "https://host%40other.org",
    "0x7f000001", "http://127.0.0.0x1", "example.org/a b"
  ]
  let mut i = 0
  while i < rejected.len() do
    let input = rejected[i]
    if not expect(resolve_input(input).is_error(), "refuse omnibox input " + input) then return false end if
    if not expect(web_address(input).is_error(), "refuse page request " + input) then return false end if
    i = i + 1
  end while
  if not expect(web_address("search terms").is_error(), "never search page input") then return false end if
  if not expect(web_address("example.org").is_error(), "require a page scheme") then return false end if
  if not expect(web_address(" https://example.org").is_error(), "reject page padding") then return false end if
  let root = "https://example.org/"
  let exact = root + repeat("a", 4096 - root.len() as i64)
  if not expect(web_address(exact).is_ok(), "allow the exact byte limit") then return false end if
  if not expect(web_address(exact + "a").is_error(), "reject oversized URL") then return false end if
  if not expect(resolve_input(repeat("π", 2049)).is_error(), "measure UTF-8 bytes") then return false end if
  return expect(resolve_input("x " + repeat("+", 1400)).is_error(), "limit encoded queries")
end fn

fn navigation() -> bool
  let a = new_history()
  let b = new_history()
  if not expect(current(a) == "" and not move_back(a) and not move_forward(a), "Home") then return false end if
  if not expect(visit(a, "A") and visit(a, "B"), "first two entries") then return false end if
  if not expect(move_back(a) and current(a) == "A", "back to A") then return false end if
  if not expect(not visit(a, "A") and can_forward(a), "reload preserves forward") then return false end if
  if not expect(move_forward(a) and current(a) == "B", "forward to B") then return false end if
  if not expect(move_back(a) and visit(a, "C") and not can_forward(a), "branch from A") then return false end if
  if not expect(visit(a, "") and move_back(a) and current(a) == "C", "return from Home") then return false end if
  if not expect(current(b) == "" and not can_back(b), "independent histories") then return false end if

  let mut i = 0
  while i < 250 do
    if not expect(visit(b, Convert.i32_to_text(i)), "append through wrap") then return false end if
    i = i + 1
  end while
  while i > 150 do
    i = i - 1
    if not expect(current(b) == Convert.i32_to_text(i), "retained entry " + Convert.i32_to_text(i)) then return false end if
    if i > 150 and not move_back(b) then return expect(false, "100 retained entries") end if
  end while
  if not expect(not can_back(b) and not move_back(b), "oldest entry reached") then return false end if
  if not expect(move_forward(b) and current(b) == "151", "forward after wrap") then return false end if
  if not expect(visit(b, "new") and not move_forward(b), "discard a wrapped forward branch") then return false end if
  return expect(move_back(b) and current(b) == "151", "keep predecessor after a wrapped branch")
end fn

fn main() -> i32
  if not addresses() then return 1 end if
  if not refusals() then return 1 end if
  if not navigation() then return 1 end if
  writeln("Photon model passed (address entry, page requests, bounded history)")
  return 0
end fn
