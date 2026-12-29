# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT

module photon.tests.engine_html

import nil.std.core
import nil.std.io
import nil.std.text
import photon.engine.dom
import photon.engine.html
import photon.engine.css
import photon.engine.layout

fn check(ok: bool, issue: text)
  if not ok then panic(issue) end if
end fn

fn parsed(source: text) -> dom_tree
  let result = parse_html(source)
  if result.is_error() then panic(result.unwrap_error()) end if
  return result.unwrap()
end fn

fn structure()
  let tree = parsed("<!DOCTYPE html><!--<p>hidden</p>--><MAIN ID='hero' id=second title=\"A > B &amp; C\" hidden>"
    + "<P>Hello <b>world</b>!<BR /><img alt='not shown'>1 < 2<p>Next</mismatch></MAIN>ok")
  check(tree.nodes[0].children.len() == 2 and tree.nodes[1].tag == "main", "declarations or case folding")
  let hero = element_by_id(tree, "hero")
  check(hero == 1 and tree.nodes[hero].attrs.len() == 3, "duplicate and valueless attributes")
  check(attribute(tree, hero, "title") == "A > B & C" and element_by_id(tree, "second") < 0, "attribute value")
  check(text_content(tree, hero) == "Hello world!1 < 2Next", "text and void elements")
  check(tree.nodes[hero].children.len() == 2 and tree.nodes[2].children.len() == 6, "paragraph scope")
  check(text_content(tree, 0) == "Hello world!1 < 2Nextok", "document order")
  let list = parsed("<ul><li>one<ul><li>inner</ul><li>two</ul>")
  check(list.nodes[1].children.len() == 2 and list.nodes[2].children.len() == 2, "nested list scope")
  check(text_content(list, 0) == "oneinnertwo", "list order")
  check(parsed("").nodes.len() == 1, "empty document")
end fn

fn omitted_head_end()
  let start = "<html><head><title>Sample</title>\n<meta charset=utf-8><!-- note -->"
    + "<style>p { color: #369 }</style>\n"
  for rest in ["<body><p>Hello</p></body>", "<p>Hello</p>", "&#32;Hello"]
    let tree = parsed(start + rest)
    let head_id = tree.nodes[1].children[0]
    check(tree.nodes[1].children.len() == 2 and tree.nodes[head_id].tag == "head", "content stayed in head")
    let styles = compute_styles(tree).unwrap()
    let scene = layout_page(tree, styles, 320).unwrap()
    let mut seen = ""
    for item in scene.items
      if item.kind == "text" then
        seen = seen + item.content
        if starts_with(rest, "<") then check(item.color == "#336699", "lost head stylesheet") end if
      end if
    end for
    check(seen == "Hello", "hidden page content or visible metadata")
  end for
end fn

fn data_modes()
  let tree = parsed("<SCRIPT>const s = '</scripted> &lt; <b>';</Script >"
    + "<style>a>b { color: #123; }</style>"
    + "<title>x &gt; y <i></title><textarea>&amp;<b>ok</b></textarea>")
  check(tree.nodes.len() == 9, "tokenized markup inside a text-only element")
  check(text_content(tree, 1) == "const s = '</scripted> &lt; <b>';", "script text changed")
  check(text_content(tree, 3) == "a>b { color: #123; }", "style text changed")
  check(text_content(tree, 5) == "x > y <i>" and text_content(tree, 7) == "&<b>ok</b>", "escapable text")
  let refs = parsed("&amp;lt; &lt;&gt;&quot;&apos; &#65;&#x3C0;&#X20AC;&#128640; &bogus; &#xGG; &amp")
  check(text_content(refs, 0) == "&lt; <>\"' Aπ€🚀 &bogus; &#xGG; &amp", "reference boundaries or encoding")
  let bom = from_bytes([239 as u8, 187 as u8, 191 as u8])
  let lines = parsed(bom + "<style>a\r\nb</style><p title='c\rd'>e&#13;f&#128;</p>")
  check(text_content(lines, 0) == "a\nbe\rf€" and attribute(lines, 3, "title") == "c\nd", "input normalization")
  let bad = parsed("&#0;&#xD800;&#1114112;&#xFFFF;&#4;&#999999999999999999999;")
  check(text_content(bad, 0) == repeat("�", 6), "invalid scalars reached native text")
end fn

fn scalar_boundaries()
  # Use literal UTF-8 bytes for the expected values, independent of the SDK converter.
  let d7ff = from_bytes([237 as u8, 159 as u8, 191 as u8])
  let e000 = from_bytes([238 as u8, 128 as u8, 128 as u8])
  let max_scalar = from_bytes([244 as u8, 143 as u8, 191 as u8, 191 as u8])
  let tree = parsed("<p title='é&#xD7FF;&#xD800;&#xDFFF;&#xE000;界'>π&#x10FFFF;&#x110000;&#0;🚀</p>")
  check(attribute(tree, 1, "title") == "é" + d7ff + "��" + e000 + "界", "surrogate boundaries in attribute")
  check(text_content(tree, 1) == "π" + max_scalar + "��🚀", "scalar limit or NUL damaged adjacent text")
end fn

fn limits()
  for bad in ["<p", "<a x=>", "<a foo='", "<a x='y'z=3>", "<!--", "<!DOCTYPE x>", "</>", "<svg>",
              "<div/>", "<script>ignored", "<style>missing", "<textarea>", "<title>", "<?x?>"]
    check(parse_html(bad).is_error(), "accepted malformed or unsupported input " + bad)
  end for
  check(parse_html(repeat("<div>", 48) + "ok").is_ok(), "rejected depth limit")
  check(parse_html(repeat("<div>", 49)).is_error(), "accepted excessive nesting")
  check(parse_html("<b" + repeat(" x", 32) + ">").is_ok(), "rejected attribute limit")
  check(parse_html("<b" + repeat(" x", 33) + ">").is_error(), "duplicate attribute budget")
  check(parse_html("<" + repeat("a", 129) + ">").is_error(), "name budget")
  check(parse_html(repeat("<br>", 1024)).is_error(), "node budget")
  let mut comments = "<!---->"
  while comments.len() < 4096 * 7
    comments = comments + comments
  end while
  check(parse_html(comments + "<br>").is_error(), "comment token budget")
  let mut block = "π"
  while block.len() < 65536
    block = block + block
  end while
  check(parse_html(block).is_ok() and parse_html(block + ".").is_error(), "UTF-8 byte budget")
  check(parse_html(from_byte(255)).is_error(), "invalid UTF-8")
end fn

fn main() -> i32
  structure()
  omitted_head_end()
  data_modes()
  scalar_boundaries()
  limits()
  writeln("Photon HTML tokenizer and tree builder passed")
  return 0
end fn
