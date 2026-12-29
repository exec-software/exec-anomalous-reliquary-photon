// Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
// SPDX-License-Identifier: MIT

//! Linux x86-64 policy for the dedicated, freshly exec'd document worker.
//! Only the broker supplies the standard descriptors. No document bytes
//! may enter the renderer until every step in confine() has succeeded.

#[cfg(not(all(
    target_os = "linux",
    target_arch = "x86_64",
    target_pointer_width = "64"
)))]
compile_error!("The Photon worker requires the Linux x86-64 syscall ABI.");

use std::io;
use std::os::raw::{c_int, c_long};

// Linux UAPI: linux/filter.h, linux/seccomp.h and asm/unistd_64.h.
#[repr(C)]
#[derive(Clone, Copy)]
struct Instruction {
    code: u16,
    yes: u8,
    no: u8,
    value: u32,
}

#[repr(C)]
struct Program {
    count: u16,
    instructions: *const Instruction,
}

extern "C" {
    fn syscall(number: c_long, ...) -> c_long;
    fn prctl(option: c_int, ...) -> c_int;
    fn getrlimit(resource: c_int, limit: *mut [u64; 2]) -> c_int;
    fn setrlimit(resource: c_int, limit: *const [u64; 2]) -> c_int;
}

const fn op(code: u16, value: u32, yes: u8, no: u8) -> Instruction {
    Instruction {
        code,
        value,
        yes,
        no,
    }
}

const fn load(offset: u32) -> Instruction {
    op(0x20, offset, 0, 0) // BPF_LD | BPF_W | BPF_ABS
}

const fn equal(value: u32, yes: u8, no: u8) -> Instruction {
    op(0x15, value, yes, no) // BPF_JMP | BPF_JEQ | BPF_K
}

const ALLOW: Instruction = op(0x06, 0x7fff0000, 0, 0); // SECCOMP_RET_ALLOW
const DENY: Instruction = op(0x06, 0x00050001, 0, 0); // SECCOMP_RET_ERRNO | EPERM
const KILL: Instruction = op(0x06, 0x80000000, 0, 0); // SECCOMP_RET_KILL_PROCESS

fn policy() -> Vec<Instruction> {
    // seccomp_data.arch, nr, then low words of the integer arguments.
    // Exact syscall numbers also exclude the x32 ABI.
    const X86_64: u32 = 0xc000003e;
    const FD: u32 = 16;
    const PROTECTION: u32 = 32;
    const FLAGS: u32 = 40;
    let mut code = vec![load(4), equal(X86_64, 1, 0), KILL, load(0)];

    // A nonmatch skips the checks and their final ALLOW, preserving nr.
    // A match always terminates inside that block.
    let mut allow = |number, checks: &[Instruction]| {
        code.push(equal(number, 0, (checks.len() + 1).try_into().unwrap()));
        code.extend_from_slice(checks);
        code.push(ALLOW);
    };
    allow(0, &[load(FD), equal(0, 1, 0), DENY]); // read
    allow(1, &[load(FD), equal(1, 2, 0), equal(2, 1, 0), DENY]); // write
    allow(5, &[load(FD), op(0x25, 2, 0, 1), DENY]); // fstat for stdio buffering

    // mmap for the allocator. Only anonymous private pages with no
    // protection bits beyond PROT_READ and PROT_WRITE may be created.
    allow(
        9,
        &[
            load(PROTECTION),
            op(0x45, !3, 0, 1),
            DENY, // BPF_JSET
            load(FLAGS),
            equal(0x22, 1, 0),
            DENY, // MAP_PRIVATE | MAP_ANONYMOUS
        ],
    );
    allow(11, &[]); // munmap
    allow(12, &[]); // brk
    allow(15, &[]); // rt_sigreturn
    allow(25, &[]); // mremap
    allow(60, &[]); // exit
    allow(202, &[]); // futex
    allow(228, &[]); // clock_gettime
    allow(231, &[]); // exit_group
    code.push(DENY);
    code
}

fn limit(resource: c_int, ceiling: u64) -> io::Result<()> {
    // On Linux x86-64 struct rlimit consists of the soft and hard u64 bounds.
    // Preserve stricter limits supplied by a service manager or login shell.
    let mut bounds = [0; 2];
    if unsafe { getrlimit(resource, &mut bounds) } != 0 {
        return Err(io::Error::last_os_error());
    }
    let cap = ceiling.min(bounds[0]).min(bounds[1]);
    bounds.fill(cap);
    if unsafe { setrlimit(resource, &bounds) } != 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(())
}

/// Irreversible. The caller must exit immediately on any failure.
pub fn confine() -> io::Result<()> {
    let code = policy();
    let filter = Program {
        count: code.len().try_into().unwrap(),
        instructions: code.as_ptr(),
    };
    // close_range, PR_SET_DUMPABLE, PR_SET_NO_NEW_PRIVS. The fresh worker
    // has exactly three broker-provided descriptors and no other threads.
    unsafe {
        if syscall(436, 3u32, u32::MAX, 0u32) != 0
            || prctl(4, 0usize, 0usize, 0usize, 0usize) != 0
            || prctl(38, 1usize, 0usize, 0usize, 0usize) != 0
        {
            return Err(io::Error::last_os_error());
        }
    }
    limit(0, 8)?; // RLIMIT_CPU, seconds across the entire document lifetime
    limit(1, 0)?; // RLIMIT_FSIZE
    limit(4, 0)?; // RLIMIT_CORE
    limit(7, 0)?; // RLIMIT_NOFILE
    limit(9, 384 * 1024 * 1024)?; // RLIMIT_AS

    // seccomp(SET_MODE_FILTER, TSYNC, &filter) copies the instructions.
    // A positive result identifies a thread that could not be confined.
    match unsafe { syscall(317, 1u32, 1u32, &filter as *const Program) } {
        0 => Ok(()),
        -1 => Err(io::Error::last_os_error()),
        _ => Err(io::Error::from(io::ErrorKind::PermissionDenied)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::io::{BufRead, BufReader, Read, Write};
    use std::os::unix::net::UnixStream;
    use std::process::{Command, Stdio};

    // Apply the irreversible process-wide filter only in this disposable child.
    fn probe() {
        confine().unwrap();
        assert_eq!(
            fs::File::open("/dev/null").unwrap_err().raw_os_error(),
            Some(1)
        );
        assert_eq!(UnixStream::pair().unwrap_err().raw_os_error(), Some(1));
        unsafe {
            // An executable anonymous mapping and traffic in the wrong direction.
            let denied = |result| {
                assert_eq!(result, -1);
                assert_eq!(io::Error::last_os_error().raw_os_error(), Some(1));
            };
            denied(syscall(9, 0usize, 4096usize, 7, 0x22, -1, 0usize));
            denied(syscall(0, 1, 0usize, 0usize));
            denied(syscall(1, 0, 0usize, 0usize));
        }
        let mut data = vec![0u8; 1024 * 1024];
        io::stdout().write_all(b"\nconfined\n").unwrap();
        io::stdout().flush().unwrap();
        io::stdin().read_exact(&mut data[..4]).unwrap();
        io::stdout().write_all(&data[..4]).unwrap();
        io::stdout().flush().unwrap();
        std::process::exit(0);
    }

    #[test]
    fn renderer_limits_and_stdio() {
        const CHILD: &str = "PHOTON_TEST_CONFINED_CHILD";
        if std::env::var_os(CHILD).is_some() {
            probe();
        }
        let mut child = Command::new(std::env::current_exe().unwrap())
            .args(["renderer_limits_and_stdio", "--nocapture"])
            .env(CHILD, "1")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .unwrap();
        let mut output = BufReader::new(child.stdout.take().unwrap());
        let ready = output
            .by_ref()
            .lines()
            .any(|line| line.unwrap() == "confined");
        assert!(ready, "worker failed before signal");
        let path = format!("/proc/{}", child.id());
        let status = fs::read_to_string(format!("{path}/status")).unwrap();
        let limits = fs::read_to_string(format!("{path}/limits")).unwrap();
        child.stdin.take().unwrap().write_all(b"ping").unwrap();
        let mut echo = String::new();
        output.read_to_string(&mut echo).unwrap();
        assert!(child.wait().unwrap().success());
        assert_eq!(echo, "ping");
        assert!(status.contains("NoNewPrivs:\t1\n"));
        assert!(status.contains("Seccomp:\t2\n"));
        for (name, cap) in [
            ("Max cpu time", 8),
            ("Max file size", 0),
            ("Max core file size", 0),
            ("Max open files", 0),
            ("Max address space", 384 * 1024 * 1024),
        ] {
            let values = limits.lines().find_map(|s| s.strip_prefix(name)).unwrap();
            for value in values.split_whitespace().take(2) {
                assert!(value.parse::<u64>().unwrap() <= cap, "{name} = {value}");
            }
        }
    }
}
