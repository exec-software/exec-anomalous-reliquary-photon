// Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
// SPDX-License-Identifier: MIT

//! The broker channel must survive the initial exec into Photon, and no
//! subsequent exec. Reserve the private descriptors before starting GTK.
#![no_std]
#![crate_type = "lib"]

use core::ffi::{c_char, c_int};

extern "C" {
    fn getenv(name: *const c_char) -> *const c_char;
    fn fcntl(fd: c_int, command: c_int, ...) -> c_int;
    fn signal(number: c_int, handler: usize) -> usize;
    fn _exit(code: c_int) -> !;
}

#[used]
#[link_section = ".init_array"]
static BEFORE_MAIN: unsafe extern "C" fn() = protect_channel;

unsafe extern "C" fn protect_channel() {
    let value = getenv(b"PHOTON_PANEL_CHANNEL\0".as_ptr().cast());
    if value.is_null() || *value != b'1' as c_char || *value.add(1) != 0 {
        return;
    }
    // Linux F_SETFD, FD_CLOEXEC. Ignore SIGPIPE so a lost broker is an
    // ordinary I/O failure instead of terminating the browser process.
    if fcntl(0, 2, 1) < 0 || fcntl(1, 2, 1) < 0 || signal(13, 1) == usize::MAX {
        _exit(1);
    }
}
