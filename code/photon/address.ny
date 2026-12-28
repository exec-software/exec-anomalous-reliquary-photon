# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.address

import nil.std.core
import nil.std.text
import photon.input
import nil.std.markup

const limit: i32 = 4096
const bad_host: text = "Check the host name and port."
const bad_scheme: text = "Use an HTTP or HTTPS address."
const too_long: text = "Use an address or search of at most 4,096 bytes."

fn decimal(value: text, maximum: i32) -> i32
  if value.len() == 0 or value.len() > 5 then return -1 end if
  let mut number = 0
  let mut i = 0
  while i < value.len() do
    let digit = byte_at(value, i as i64) as i32 - 48
    if digit < 0 or digit > 9 then return -1 end if
    number = number * 10 + digit
    i = i + 1
  end while
  if number > maximum then return -1 end if
  return number
end fn

fn ipv4(host: text) -> bool
  let octets = nil.std.text::split(host, ".")
  if octets.length() != 4 then return false end if
  let mut i = 0
  while i < 4 do
    let part = octets.items[i]
    if decimal(part, 255) < 0 then return false end if
    if part.len() > 1 and starts_with(part, "0") then return false end if
    i = i + 1
  end while
  return true
end fn

fn hex_digit(b: i64) -> bool
  return (b >= 48 and b <= 57) or (b >= 65 and b <= 70) or (b >= 97 and b <= 102)
end fn

# A compressed IPv6 address must omit at least one 16-bit group.
fn ipv6_side(side: text, allow_ipv4: bool) -> i32
  if side == "" then return 0 end if
  let groups = nil.std.text::split(side, ":")
  let mut i = 0
  while i < groups.length() do
    let group = groups.items[i]
    if allow_ipv4 and i + 1 == groups.length() and ipv4(group) then return i + 2 end if
    if group == "" or group.len() > 4 then return -1 end if
    let mut j = 0
    while j < group.len() do
      if not hex_digit(byte_at(group, j as i64)) then return -1 end if
      j = j + 1
    end while
    i = i + 1
  end while
  return i
end fn

fn ipv6(host: text) -> bool
  if host.len() > 45 then return false end if
  let gap = index_of(host, "::") as i32
  if gap < 0 then return ipv6_side(host, true) == 8 end if
  let left = ipv6_side(host.substr(0, gap), false)
  let right = ipv6_side(host.substr(gap + 2, host.len() - gap - 2), true)
  return left >= 0 and right >= 0 and left + right < 8
end fn

# Use ASCII DNS names (including punycode) and unambiguous IP literals.
# Numeric final labels may trigger legacy IPv4 parsing in a web engine.
fn host_name(host: text) -> bool
  if host == "" or host.len() > 253 then return false end if
  let labels = nil.std.text::split(host, ".")
  let mut i = 0
  while i < labels.length() do
    let label = labels.items[i]
    if label == "" or label.len() > 63 then return false end if
    if starts_with(label, "-") or ends_with(label, "-") then return false end if
    let mut numeric = true
    let mut j = 0
    while j < label.len() do
      let b = byte_at(label, j as i64)
      if b < 48 or b > 57 then
        numeric = false
        if b != 45 and (b < 97 or b > 122) and (b < 65 or b > 90) then return false end if
      end if
      j = j + 1
    end while
    if i + 1 == labels.length() then
      if numeric then return ipv4(host) end if
      if starts_with(label, "0x") or starts_with(label, "0X") then
        let mut k = 2
        while k < label.len() and hex_digit(byte_at(label, k as i64)) do
          k = k + 1
        end while
        if k == label.len() then return false end if
      end if
    end if
    i = i + 1
  end while
  return true
end fn

fn authority_of(value: text) -> text
  let mut i = 0
  while i < value.len() do
    let b = byte_at(value, i as i64)
    if b == 47 or b == 63 or b == 35 then break end if
    i = i + 1
  end while
  return value.substr(0, i)
end fn

fn parse_authority(authority: text, explicit_scheme: bool) -> Result<text, text>
  if contains(authority, "@") then
    return Result.Error("Remove the username and password from the address.")
  end if
  if authority.len() > 259 then return Result.Error(bad_host) end if
  let mut end_host = authority.len()
  if starts_with(authority, "[") then
    let close = index_of(authority, "]") as i32
    if close < 2 then return Result.Error(bad_host) end if
    if not ipv6(authority.substr(1, close - 1)) then return Result.Error(bad_host) end if
    end_host = close + 1
  else
    let colon = index_of(authority, ":") as i32
    if colon >= 0 then end_host = colon end if
    let name = authority.substr(0, end_host)
    # A single word with a colon could be a non-web scheme. Require an
    # explicit scheme for intranet names with ports other than localhost.
    if not explicit_scheme and colon >= 0 and not contains(name, ".") then
      if to_lower(name) != "localhost" then return Result.Error(bad_scheme) end if
    end if
    if not host_name(name) then return Result.Error(bad_host) end if
  end if
  if end_host < authority.len() then
    if authority.substr(end_host, 1) != ":" then return Result.Error(bad_host) end if
    let port = authority.substr(end_host + 1, authority.len() - end_host - 1)
    if decimal(port, 65535) <= 0 then return Result.Error(bad_host) end if
  end if
  return Result.Ok(to_lower(authority.substr(0, end_host)))
end fn

fn scheme_length(value: text) -> i32
  if value.len() >= 8 then
    if to_lower(value.substr(0, 8)) == "https://" then return 8 end if
  end if
  if value.len() >= 7 then
    if to_lower(value.substr(0, 7)) == "http://" then return 7 end if
  end if
  return 0
end fn

fn resolve_web(value: text, prefix: i32) -> Result<text, text>
  let rest = value.substr(prefix, value.len() - prefix)
  let authority = authority_of(rest)
  let checked = parse_authority(authority, prefix != 0)
  if checked.is_error() then return Result.Error(checked.unwrap_error()) end if
  let mut i = authority.len()
  while i < rest.len() do
    let b = byte_at(rest, i as i64)
    if b == 32 or b == 92 or b == 34 or b == 60 or b == 62 then
      return Result.Error("Check the path for spaces or invalid characters.")
    end if
    if b == 37 then
      if not hex_digit(byte_at(rest, (i + 1) as i64)) or not hex_digit(byte_at(rest, (i + 2) as i64)) then
        return Result.Error("Check the percent escapes in the address.")
      end if
    end if
    i = i + 1
  end while

  let host = checked.unwrap()
  let local = host == "localhost" or host == "127.0.0.1" or host == "[::1]"
  let mut scheme = "https://"
  if prefix == 7 or (prefix == 0 and local) then scheme = "http://" end if
  if scheme.len() + rest.len() > limit then return Result.Error(too_long) end if
  return Result.Ok(scheme + rest)
end fn

# Response URLs are only displayed. WebKit can accept intranet hosts and
# literal percent signs that the typed address resolver would refuse.
pub fn display_source(url: text) -> bool
  if url.len() > limit or not plain_text(url) or contains(url, " ") or contains(url, "\\") then return false end if
  let prefix = scheme_length(url)
  if prefix == 0 then return false end if
  let authority = authority_of(url.substr(prefix, url.len() - prefix))
  return authority != "" and not contains(authority, "@")
end fn

# Page requests never reach the search provider or acquire an implicit scheme.
pub fn web_address(raw: text) -> Result<text, text>
  if raw.len() > limit then return Result.Error(too_long) end if
  if not plain_text(raw) then return Result.Error("Remove control characters from the address.") end if
  let prefix = scheme_length(raw)
  if prefix == 0 then return Result.Error(bad_scheme) end if
  return resolve_web(raw, prefix)
end fn

pub fn resolve_input(raw: text) -> Result<text, text>
  if raw.len() > limit then return Result.Error(too_long) end if
  if not plain_text(raw) then return Result.Error("Remove control characters from the address.") end if
  let value = trim(raw)
  if value == "" then return Result.Error("Enter a web address or search terms.") end if
  let prefix = scheme_length(value)
  let space = index_of(value, " ") as i32
  # Treat a single search word like a phrase. An explicit scheme can
  # address a single-label intranet host without sending it to search.
  let word = not contains(value, ".") and not contains(value, "/")
    and not contains(value, ":") and not contains(value, "\\")
    and not contains(value, "@") and to_lower(value) != "localhost"
    and not starts_with(to_lower(value), "0x")
  if prefix == 0 and (space > 0 or word) then
    # Never submit a mistaken scheme or a credential-bearing address as a query.
    let mut first = value
    if space > 0 then first = value.substr(0, space) end if
    if contains(first, ":") or contains(first, "/") or contains(first, "\\") then
      return Result.Error("Check the address before searching.")
    end if
    if contains(authority_of(value), "@") then
      return Result.Error("Check the address before searching.")
    end if
    let query = "https://html.duckduckgo.com/html/?q=" + nil.std.markup::escape_url_component(value)
    if query.len() > limit then return Result.Error(too_long) end if
    return Result.Ok(query)
  end if
  return resolve_web(value, prefix)
end fn
