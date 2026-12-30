// Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
// SPDX-License-Identifier: MIT

//! Private to a single network preview. Neither the renderer nor the shell
//! receives the requested URL, history list or effective response URL.

use super::{invalid, loopback};
use std::collections::VecDeque;
use std::io::{self, Write};

const HISTORY: usize = 32;

#[derive(Default)]
pub struct Bindings {
    // Paint operation -> absolute, same-origin URL.
    links: Vec<(usize, String)>,
}

fn field(input: &mut &[u8], max: usize) -> io::Result<usize> {
    let end = input
        .iter()
        .take(5)
        .position(|&b| b == b'|')
        .ok_or_else(invalid)?;
    let digits = &input[..end];
    if end == 0 || (end > 1 && digits[0] == b'0') || !digits.iter().all(u8::is_ascii_digit) {
        return Err(invalid());
    }
    let n = digits.iter().fold(0, |v, b| 10 * v + (b - b'0') as usize);
    if n > max {
        return Err(invalid());
    }
    *input = &input[end + 1..];
    Ok(n)
}

impl Bindings {
    // Parse the optional worker table before publishing any part of it.
    // The trusted shell validates every operation against the P1 text runs.
    pub fn decode(base: &str, line: Vec<u8>) -> io::Result<(Self, Vec<u8>)> {
        if line.starts_with(b"P1|") || line == b"L1\n" {
            return Ok((Self::default(), line));
        }
        let mut input = line.strip_prefix(b"A1|").ok_or_else(invalid)?;
        let count = field(&mut input, 256)?;
        let mut previous = None;
        let mut links = Vec::new();
        for _ in 0..count {
            let op = field(&mut input, 4095)?;
            let len = field(&mut input, 2048)?;
            if matches!(previous, Some(prior) if op <= prior)
                || len == 0
                || input.get(len) != Some(&b'|')
            {
                return Err(invalid());
            }
            previous = Some(op);
            let reference = std::str::from_utf8(&input[..len]).map_err(|_| invalid())?;
            input = &input[len + 1..];
            if line.len() - input.len() > 65536 {
                return Err(invalid());
            }
            if let Ok(url) = loopback::link(base, reference) {
                links.push((op, url));
            }
        }
        if count == 0 || !input.starts_with(b"P1|") {
            return Err(invalid());
        }
        let mut frame = Vec::new();
        if !links.is_empty() {
            write!(frame, "D1|{}|", links.len())?;
            // Consecutive runs with the same destination share a focus stop.
            let mut first = 0;
            for (i, (op, url)) in links.iter().enumerate() {
                if i == 0 || links[i - 1].0 + 1 != *op || links[i - 1].1 != *url {
                    first = *op;
                }
                write!(frame, "{op}|{first}|")?;
            }
        }
        frame.extend_from_slice(input);
        Ok((Self { links }, frame))
    }
}

pub struct Navigation {
    entries: VecDeque<String>,
    cursor: usize,
    generation: u64,
    consumed: bool,
    width: u16,
    bindings: Bindings,
}

impl Navigation {
    pub fn new(url: Vec<u8>) -> io::Result<Self> {
        loopback::validate(&url)?;
        Ok(Self {
            entries: VecDeque::from([String::from_utf8(url).map_err(|_| invalid())?]),
            cursor: 0,
            generation: 0,
            consumed: false,
            width: 0,
            bindings: Bindings::default(),
        })
    }

    pub fn begin(&mut self, generation: u64) -> io::Result<String> {
        if generation <= self.generation {
            return Err(invalid());
        }
        self.generation = generation;
        self.consumed = false;
        self.clear(generation);
        Ok(self.entries[self.cursor].clone())
    }

    pub fn publish(&mut self, generation: u64, width: u16, bindings: Bindings) {
        if generation == self.generation && !self.consumed {
            self.width = width;
            self.bindings = bindings;
        }
    }

    pub fn clear(&mut self, generation: u64) {
        self.publish(generation, 0, Bindings::default());
    }

    // The shell waits only for this in-memory decision. It then retires
    // the old renderer and requests the selected entry in a new generation.
    pub fn travel(&mut self, id: u64, width: u16, action: &str) -> &'static str {
        if self.generation != id || id == 0 || self.consumed {
            return "-";
        }
        match action {
            "back" if self.cursor > 0 => self.cursor -= 1,
            "forward" if self.cursor + 1 < self.entries.len() => self.cursor += 1,
            _ => {
                if width == 0 || width != self.width {
                    return "-";
                }
                let Some((_, url)) = self
                    .bindings
                    .links
                    .iter()
                    .find(|(op, _)| op.to_string() == action)
                else {
                    return "-";
                };
                self.entries.truncate(self.cursor + 1);
                self.entries.push_back(url.clone());
                if self.entries.len() > HISTORY {
                    self.entries.pop_front();
                }
                self.cursor = self.entries.len() - 1;
            }
        }
        self.clear(id);
        self.consumed = true;
        match (self.cursor > 0, self.cursor + 1 < self.entries.len()) {
            (true, true) => "11",
            (true, false) => "10",
            (false, true) => "01",
            (false, false) => "00",
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const ENTRY: &str = "http://127.0.0.1:8123/start";
    const EFFECTIVE: &str = "http://127.0.0.1:8123/docs/guide/index?query";

    fn navigation() -> Navigation {
        Navigation::new(ENTRY.as_bytes().to_vec()).unwrap()
    }

    fn decode(entries: &str) -> io::Result<(Bindings, Vec<u8>)> {
        Bindings::decode(EFFECTIVE, format!("A1|{entries}P1|paint\n").into_bytes())
    }

    #[test]
    fn approved_runs_are_numeric_and_only_adjacent_targets_share_focus() {
        let (bindings, frame) =
            decode("6|0|4|../a|1|4|../a|2|3|a|b|3|4|../a|4|15|javascript:void|5|2|?x|").unwrap();
        assert_eq!(frame, b"D1|4|0|0|1|0|3|3|5|5|P1|paint\n");
        assert_eq!(bindings.links[0].1, "http://127.0.0.1:8123/docs/a");
        assert_eq!(
            bindings.links[3].1,
            "http://127.0.0.1:8123/docs/guide/index?x"
        );
        for denied in [
            "http://127.0.0.1:8124/no",
            "#footer",
            "file:///index",
            "//host/path",
        ] {
            let (bindings, frame) = decode(&format!("1|0|{}|{denied}|", denied.len())).unwrap();
            assert_eq!(frame, b"P1|paint\n");
            assert!(bindings.links.is_empty());
        }
    }

    #[test]
    fn refuse_partial_or_ambiguous_tables() {
        for header in [
            "0|",
            "01|0|1|x|",
            "257|",
            "1|4096|1|x|",
            "1|0|0||",
            "1|0|2049|x|",
            "1|0|4|a|",
            "1|0|1|λ|",
            "2|0|1|x|",
            "2|0|1|x|0|1|y|",
            "2|1|1|x|0|1|y|",
            "1|0|1|x|extra|",
            "1|0|1|x|A1|",
            "1|0|+1|a|",
        ] {
            assert!(decode(header).is_err(), "{header}");
        }
        let mut large = String::from("32|");
        for n in 0..32 {
            large.push_str(&format!("{n}|2048|{}|", "x".repeat(2048)));
        }
        assert!(decode(&large).is_err());
    }

    #[test]
    fn clicks_expire_on_reflow_and_history_replays_the_requested_url() {
        let mut nav = navigation();
        assert_eq!(nav.begin(8).unwrap(), ENTRY);
        nav.publish(8, 640, decode("1|3|4|../a|").unwrap().0);
        for action in ["back", "forward", "2", "03", "3 ", "/new"] {
            assert_eq!(nav.travel(8, 640, action), "-");
        }
        assert_eq!(nav.travel(7, 640, "3"), "-");
        assert_eq!(nav.travel(8, 641, "3"), "-");
        nav.clear(8);
        assert_eq!(nav.travel(8, 640, "3"), "-");
        nav.publish(8, 480, decode("1|4|4|../a|").unwrap().0);
        assert_eq!(nav.travel(8, 480, "4"), "10");
        assert_eq!(nav.travel(8, 480, "back"), "-");
        assert!(nav.begin(8).is_err());
        assert_eq!(nav.begin(10).unwrap(), "http://127.0.0.1:8123/docs/a");
        nav.publish(8, 480, decode("1|4|4|../a|").unwrap().0);
        assert_eq!(nav.travel(10, 480, "4"), "-");
        assert_eq!(nav.travel(10, 0, "back"), "01");
        assert_eq!(nav.begin(11).unwrap(), ENTRY);
        assert_eq!(nav.travel(11, 640, "forward"), "10");
        assert_eq!(nav.begin(12).unwrap(), nav.begin(13).unwrap());
        assert_eq!(nav.travel(13, 0, "back"), "01");
        assert_eq!(nav.begin(14).unwrap(), ENTRY);
        nav.publish(14, 640, decode("1|1|4|/new|").unwrap().0);
        assert_eq!(nav.travel(14, 640, "1"), "10");
        assert_eq!(nav.begin(15).unwrap(), "http://127.0.0.1:8123/new");
        assert_eq!(nav.travel(15, 640, "forward"), "-");
    }

    #[test]
    fn oldest_entry_is_evicted_without_shifting_the_current_visit() {
        let mut nav = navigation();
        for i in 1..=40 {
            nav.begin(i).unwrap();
            let reference = format!("/{i}");
            nav.publish(
                i,
                320,
                decode(&format!("1|0|{}|{reference}|", reference.len()))
                    .unwrap()
                    .0,
            );
            assert_eq!(nav.travel(i, 320, "0"), "10");
        }
        assert_eq!(nav.entries.len(), HISTORY);
        assert_eq!(nav.begin(41).unwrap(), "http://127.0.0.1:8123/40");
        for i in 41..72 {
            assert_eq!(
                nav.travel(i, 320, "back"),
                if i == 71 { "01" } else { "11" }
            );
            nav.begin(i + 1).unwrap();
        }
        assert_eq!(nav.travel(72, 320, "back"), "-");
        assert_eq!(nav.begin(73).unwrap(), "http://127.0.0.1:8123/9");
    }
}
