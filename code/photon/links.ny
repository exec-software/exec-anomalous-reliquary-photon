# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.links

import nil.std.core
import photon.address

# The toolbar sends back only the serial. The application owns both URLs
# and the original WebView handle. An offer cannot outlive its document.
pub struct link_offer
  serial: text
  handle: i64
  source: text
  destination: text
end struct

pub fn no_link() -> link_offer
  return link_offer { serial: "", handle: 0, source: "", destination: "" }
end fn

pub fn offer_link(serial: i64, handle: i64, source: text, destination: text) -> link_offer
  if serial <= 0 or handle == 0 or source == "" then return no_link() end if
  let address = web_address(destination)
  if address.is_error() then return no_link() end if
  return link_offer {
    serial: Convert.i64_to_text(serial), handle: handle, source: source, destination: address.unwrap()
  }
end fn

pub fn matches_link(item: link_offer, serial: text, handle: i64, source: text) -> bool
  return serial != "" and item.serial == serial and item.handle == handle and item.source == source
end fn
