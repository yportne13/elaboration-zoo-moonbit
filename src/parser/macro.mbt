/// `macro_rules`: matchers, transcribers and token splicing.
///
/// Port of upstream `parser/macros.rs` plus the macro half of
/// `parser/mod.rs` (`p_macro_*_single`, `p_macro_def`, and the
/// `p_raw` / `p_decl` expansion hooks).

///|
/// Piece of a matcher pattern.
pub(all) enum MacroFragment {
  MFIdent
  MFRaw
  MFParam
  MFName(Spanned)
}

///|
/// Matcher tree.
pub(all) enum MacroMatcher {
  MToken(TokenKind, Spanned)
  MMetavar(Spanned, MacroFragment)
  MMany0(MacroMatcher)
  MMany1(MacroMatcher)
  MOptional(MacroMatcher)
  MSequence(Array[MacroMatcher])
}

///|
/// Transcriber tree.
pub(all) enum MacroTranscriber {
  TGroup(MacroTranscriber)
  TBasic(Array[Token])
  TSequence(Array[MacroTranscriber])
  TBuiltIn
}

///|
/// One `(matcher) => transcriber` rule.
pub(all) struct MacroRule {
  matcher : MacroMatcher
  transcriber : MacroTranscriber
}

///|
/// A named capture produced while matching.
priv struct Capture {
  name : String
  toks : Array[Token]
}

///|
/// Maximum nested macro expansions (upstream uses the same budget).
fn macro_depth_limit() -> Int32 {
  64
}

///|
fn copy_tokens(toks : Array[Token], from : Int32, to : Int32) -> Array[Token] {
  let out : Array[Token] = []
  let mut i = from
  while i < to && i < toks.length() {
    out.push(toks[i])
    i = i + 1
  }
  out
}

///|
fn trim_endlines(toks : Array[Token]) -> Array[Token] {
  let mut start = 0
  let mut end = toks.length()
  while start < end && toks[start].kind == EndLine {
    start = start + 1
  }
  while end > start && toks[end - 1].kind == EndLine {
    end = end - 1
  }
  copy_tokens(toks, start, end)
}

///|
fn lookup_rules(
  macros : Array[(String, Array[MacroRule])],
  name : String,
) -> Array[MacroRule]? {
  let mut i = 0
  while i < macros.length() {
    if macros[i].0 == name {
      return Some(macros[i].1)
    }
    i = i + 1
  }
  None
}

///|
fn find_capture(caps : Array[Capture], name : String) -> Capture? {
  let mut i = 0
  while i < caps.length() {
    if caps[i].name == name {
      return Some(caps[i])
    }
    i = i + 1
  }
  None
}

///|
fn captures_named(caps : Array[Capture], name : String) -> Array[Capture] {
  let out : Array[Capture] = []
  let mut i = 0
  while i < caps.length() {
    if caps[i].name == name {
      out.push(caps[i])
    }
    i = i + 1
  }
  out
}

///|
/// Metavariable names referenced by a transcriber.
fn used_metavars(tr : MacroTranscriber) -> Array[String] {
  let out : Array[String] = []
  collect_metavars(tr, out)
  out
}

///|
fn collect_metavars(tr : MacroTranscriber, out : Array[String]) -> Unit {
  match tr {
    TBasic(tokens) => {
      let mut i = 0
      while i < tokens.length() {
        if tokens[i].kind == MacroIdent && !out.contains(tokens[i].text) {
          out.push(tokens[i].text)
        }
        i = i + 1
      }
    }
    TSequence(items) => {
      let mut i = 0
      while i < items.length() {
        collect_metavars(items[i], out)
        i = i + 1
      }
    }
    TGroup(inner) => collect_metavars(inner, out)
    TBuiltIn => ()
  }
}

///|
/// Find the `)` matching the `(` at `open`.
fn find_close_paren(toks : Array[Token], open : Int32) -> Int32? {
  let mut depth = 0
  let mut i = open
  while i < toks.length() {
    let k = toks[i].kind
    if k == LParen {
      depth = depth + 1
    } else if k == RParen {
      depth = depth - 1
      if depth == 0 {
        return Some(i)
      }
    }
    i = i + 1
  }
  None
}

// ── matcher parsing ─────────────────────────────────────────────────────

///|
fn Parser::p_matcher_all(self : Parser) -> Array[MacroMatcher] raise ParseErr {
  let out : Array[MacroMatcher] = []
  let mut stop = false
  while !stop {
    match self.attempt(p => p.p_macro_matcher_single()) {
      Some(m) => out.push(m)
      None => stop = true
    }
  }
  if self.pos < self.toks.length() {
    self.fail("unexpected token in macro matcher")
  }
  out
}

///|
fn matcher_of(seq : Array[MacroMatcher]) -> MacroMatcher {
  if seq.length() == 1 {
    seq[0]
  } else {
    MSequence(seq)
  }
}

///|
fn Parser::p_macro_fragment(self : Parser) -> MacroFragment raise ParseErr {
  if self.peek() != Ident {
    self.fail("expect fragment kind")
  }
  let t = self.advance()
  match t.text {
    "ident" => MFIdent
    "raw" => MFRaw
    "params" => MFParam
    _ => MFName(Spanned::{ span: t.span, text: t.text, })
  }
}

///|
fn Parser::p_macro_group_matcher(self : Parser) -> MacroMatcher raise ParseErr {
  // self.pos points at `$`; the group's `(` follows.
  if self.peek_at(1) != LParen {
    self.fail("expect `(`")
  }
  match find_close_paren(self.toks, self.pos + 1) {
    Some(close) => {
      let inner = trim_endlines(copy_tokens(self.toks, self.pos + 2, close))
      let child = Parser::{
        toks: inner,
        pos: 0,
        furthest: 0,
        macros: self.macros,
        macro_depth: self.macro_depth,
      }
      let seq = child.p_matcher_all()
      self.pos = close + 1
      if !(self.at(Op) &&
        (
          self.cur().text == "*" ||
          self.cur().text == "+" ||
          self.cur().text == "?"
        )) {
        self.fail("expect `*`, `+` or `?`")
      }
      let op = self.cur().text
      self.pos = self.pos + 1
      let m = matcher_of(seq)
      if op == "*" {
        MMany0(m)
      } else if op == "+" {
        MMany1(m)
      } else {
        MOptional(m)
      }
    }
    None => {
      self.fail("unmatched `(` in macro matcher")
      MSequence([])
    }
  }
}

///|
fn is_literal_matcher_kind(k : TokenKind) -> Bool {
  match k {
    Ident
    | Op
    | Num
    | LSquare
    | RSquare
    | LCurly
    | RCurly
    | LetKeyword
    | ForKeyword => true
    Eq | Dot | Hole | Colon | LParen | RParen | Semi | Comma | CaseKeyword =>
      true
    ByKeyword | MatchKeyword => true
    _ => false
  }
}

///|
fn Parser::p_macro_matcher_single(self : Parser) -> MacroMatcher raise ParseErr {
  if self.peek() == MacroIdent {
    let name = spanned_of(self.advance())
    if self.peek() != Colon {
      self.fail("expect `:`")
    }
    self.pos = self.pos + 1
    let fragment = self.p_macro_fragment()
    return MMetavar(name, fragment)
  }
  if self.at(Op) && self.cur().text == "$" && self.peek_at(1) == LParen {
    return self.p_macro_group_matcher()
  }
  if is_literal_matcher_kind(self.peek()) {
    let t = self.advance()
    return MToken(t.kind, spanned_of(t))
  }
  self.fail("expect macro matcher")
  MSequence([])
}

///|
fn Parser::p_macro_matcher_paren(self : Parser) -> MacroMatcher raise ParseErr {
  if self.peek() != LParen {
    self.fail("expect `(`")
  }
  match find_close_paren(self.toks, self.pos) {
    Some(close) => {
      let inner = trim_endlines(copy_tokens(self.toks, self.pos + 1, close))
      let child = Parser::{
        toks: inner,
        pos: 0,
        furthest: 0,
        macros: self.macros,
        macro_depth: self.macro_depth,
      }
      let seq = child.p_matcher_all()
      self.pos = close + 1
      matcher_of(seq)
    }
    None => {
      self.fail("unmatched `(`")
      MSequence([])
    }
  }
}

// ── transcriber parsing ─────────────────────────────────────────────────

///|
fn Parser::p_transcriber_group(
  self : Parser,
  chunks : Array[MacroTranscriber],
  start : Int32,
) -> Int32 raise ParseErr {
  // Flush `[start, pos)` then parse one `$( ... )op` group; returns the new
  // chunk start.
  chunks.push(TBasic(copy_tokens(self.toks, start, self.pos)))
  self.pos = self.pos + 2
  let inner = self.p_transcriber()
  if self.peek() != RParen {
    self.fail("expect `)`")
  }
  self.pos = self.pos + 1
  if !(self.at(Op) &&
    (self.cur().text == "*" || self.cur().text == "+" || self.cur().text == "?")) {
    self.fail("expect `*`, `+` or `?`")
  }
  self.pos = self.pos + 1
  chunks.push(TGroup(inner))
  self.pos
}

///|
fn Parser::p_transcriber_braced(
  self : Parser,
) -> MacroTranscriber raise ParseErr {
  let chunks : Array[MacroTranscriber] = []
  self.pos = self.pos + 1
  if self.at(EndLine) {
    self.pos = self.pos + 1
  }
  let mut start = self.pos
  let mut depth = 1
  let mut done = false
  while !done {
    if self.pos >= self.toks.length() {
      self.fail("unterminated macro body")
    }
    let k = self.peek()
    if k == RCurly {
      depth = depth - 1
      if depth == 0 {
        let end = if self.pos > start && self.toks[self.pos - 1].kind == EndLine {
          self.pos - 1
        } else {
          self.pos
        }
        chunks.push(TBasic(copy_tokens(self.toks, start, end)))
        self.pos = self.pos + 1
        done = true
      } else {
        self.pos = self.pos + 1
      }
    } else if k == LCurly {
      depth = depth + 1
      self.pos = self.pos + 1
    } else if k == Op && self.cur().text == "$" && self.peek_at(1) == LParen {
      start = self.p_transcriber_group(chunks, start)
    } else {
      self.pos = self.pos + 1
    }
  }
  TSequence(chunks)
}

///|
fn Parser::p_transcriber_flat(self : Parser) -> MacroTranscriber raise ParseErr {
  let chunks : Array[MacroTranscriber] = []
  let mut start = self.pos
  let mut done = false
  while !done && self.pos < self.toks.length() {
    let k = self.peek()
    let closes_group = k == RParen &&
      self.peek_at(1) == Op &&
      (
        self.toks[self.pos + 1].text == "*" ||
        self.toks[self.pos + 1].text == "+" ||
        self.toks[self.pos + 1].text == "?"
      )
    if k == Eof || k == RCurly || closes_group {
      done = true
    } else if k == EndLine && self.peek_at(1) == RCurly {
      done = true
    } else if k == Op && self.cur().text == "$" && self.peek_at(1) == LParen {
      start = self.p_transcriber_group(chunks, start)
    } else {
      self.pos = self.pos + 1
    }
  }
  chunks.push(TBasic(copy_tokens(self.toks, start, self.pos)))
  TSequence(chunks)
}

///|
fn Parser::p_transcriber(self : Parser) -> MacroTranscriber raise ParseErr {
  if self.at(LCurly) {
    return self.p_transcriber_braced()
  }
  self.p_transcriber_flat()
}

// ── macro_rules definition ──────────────────────────────────────────────

///|
fn Parser::p_macro_export_attr(self : Parser) -> Bool {
  if self.at(Op) && self.cur().text == "#" && self.peek_at(1) == LSquare {
    if self.peek_at(2) == Ident &&
      self.toks[self.pos + 2].text == "macro_export" &&
      self.peek_at(3) == RSquare {
      self.pos = self.pos + 4
      self.skip_endlines()
      return true
    }
  }
  false
}

///|
fn Parser::p_macro_def(self : Parser) -> Unit raise ParseErr {
  let _exported = self.p_macro_export_attr()
  if self.peek() != MacroKeyword {
    self.fail("expect `macro_rules`")
  }
  self.pos = self.pos + 1
  if self.peek() != Ident {
    self.fail("expect macro name")
  }
  let name = spanned_of(self.advance())
  if self.peek() != LCurly {
    self.fail("expect `{`")
  }
  self.pos = self.pos + 1
  self.skip_endlines()
  let rules : Array[MacroRule] = []
  let mut done = false
  while !done {
    let matcher = self.p_macro_matcher_paren()
    if self.peek() != DoubleArrow {
      self.fail("expect `=>`")
    }
    self.pos = self.pos + 1
    let transcriber = self.p_transcriber()
    rules.push(MacroRule::{ matcher, transcriber, })
    if self.at(Semi) {
      self.pos = self.pos + 1
      self.skip_endlines()
      if self.at(RCurly) {
        done = true
      }
    } else {
      done = true
    }
  }
  self.skip_endlines()
  if self.peek() != RCurly {
    self.fail("expect `}`")
  }
  self.pos = self.pos + 1
  // Register, replacing a previous definition of the same name.
  let mut replaced = false
  let mut i = 0
  while i < self.macros.length() {
    if self.macros[i].0 == name.text {
      self.macros[i] = (name.text, rules)
      replaced = true
    }
    i = i + 1
  }
  if !replaced {
    self.macros.push((name.text, rules))
  }
}

// ── matching ────────────────────────────────────────────────────────────

///|
fn Parser::match_one(
  self : Parser,
  m : MacroMatcher,
) -> Array[Capture] raise ParseErr {
  match m {
    MToken(kind, text) => {
      if self.peek() != kind || self.cur().text != text.text {
        self.fail("macro pattern expects `" + text.text + "`")
      }
      self.pos = self.pos + 1
      let caps : Array[Capture] = []
      if self.at(EndLine) {
        self.pos = self.pos + 1
      }
      caps
    }
    MMetavar(name, frag) =>
      match frag {
        MFIdent => {
          if self.peek() != Ident {
            self.fail("macro pattern expects an identifier")
          }
          let t = self.advance()
          [Capture::{ name: name.text, toks: [t], }]
        }
        MFRaw => {
          let start = self.pos
          let _v = self.p_raw()
          [
            Capture::{
              name: name.text,
              toks: copy_tokens(self.toks, start, self.pos),
            },
          ]
        }
        MFParam => {
          let start = self.pos
          let _b = self.p_pi_binder()
          [
            Capture::{
              name: name.text,
              toks: copy_tokens(self.toks, start, self.pos),
            },
          ]
        }
        MFName(n) =>
          match lookup_rules(self.macros, n.text) {
            Some(rs) => {
              let mut i = 0
              let mut found : Array[Capture]? = None
              while i < rs.length() && found is None {
                let save = self.pos
                match self.attempt(p => p.match_one(rs[i].matcher)) {
                  Some(caps) => {
                    let spliced = self.splice(rs[i].transcriber, caps)
                    found = Some([Capture::{ name: name.text, toks: spliced, }])
                  }
                  None => self.pos = save
                }
                i = i + 1
              }
              match found {
                Some(c) => c
                None => {
                  self.fail("macro `" + n.text + "` did not match")
                  []
                }
              }
            }
            None => {
              self.fail("unknown macro `" + n.text + "`")
              []
            }
          }
      }
    MMany0(inner) => {
      let caps : Array[Capture] = []
      while self.at(EndLine) {
        self.pos = self.pos + 1
      }
      let mut done = false
      while !done {
        let save = self.pos
        match self.attempt(p => p.match_one(inner)) {
          Some(more) =>
            if self.pos == save {
              done = true
            } else {
              let mut i = 0
              while i < more.length() {
                caps.push(more[i])
                i = i + 1
              }
              if self.at(EndLine) {
                self.pos = self.pos + 1
              }
            }
          None => done = true
        }
      }
      caps
    }
    MMany1(inner) => {
      while self.at(EndLine) {
        self.pos = self.pos + 1
      }
      let save = self.pos
      let first = self.match_one(inner)
      if self.pos == save {
        self.fail("macro repetition matched nothing")
      }
      let caps : Array[Capture] = []
      let mut i = 0
      while i < first.length() {
        caps.push(first[i])
        i = i + 1
      }
      let mut done = false
      while !done {
        let s = self.pos
        match self.attempt(p => p.match_one(inner)) {
          Some(more) =>
            if self.pos == s {
              done = true
            } else {
              let mut j = 0
              while j < more.length() {
                caps.push(more[j])
                j = j + 1
              }
              if self.at(EndLine) {
                self.pos = self.pos + 1
              }
            }
          None => done = true
        }
      }
      caps
    }
    MOptional(inner) => {
      while self.at(EndLine) {
        self.pos = self.pos + 1
      }
      let after_endlines = self.pos
      match self.attempt(p => p.match_one(inner)) {
        Some(caps) => caps
        None => {
          self.pos = after_endlines
          []
        }
      }
    }
    MSequence(seq) => {
      let caps : Array[Capture] = []
      let mut i = 0
      while i < seq.length() {
        let more = self.match_one(seq[i])
        let mut j = 0
        while j < more.length() {
          caps.push(more[j])
          j = j + 1
        }
        i = i + 1
      }
      caps
    }
  }
}

// ── splicing ────────────────────────────────────────────────────────────

///|
fn Parser::splice(
  self : Parser,
  tr : MacroTranscriber,
  caps : Array[Capture],
) -> Array[Token] raise ParseErr {
  match tr {
    TBasic(tokens) => {
      let out : Array[Token] = []
      let mut i = 0
      while i < tokens.length() {
        let t = tokens[i]
        if t.kind == MacroIdent {
          match find_capture(caps, t.text) {
            Some(c) => {
              let mut j = 0
              while j < c.toks.length() {
                out.push(c.toks[j])
                j = j + 1
              }
            }
            None => out.push(t)
          }
        } else {
          out.push(t)
        }
        i = i + 1
      }
      out
    }
    TSequence(items) => {
      let out : Array[Token] = []
      let mut i = 0
      while i < items.length() {
        let sub = self.splice(items[i], caps)
        let mut j = 0
        while j < sub.length() {
          out.push(sub[j])
          j = j + 1
        }
        i = i + 1
      }
      out
    }
    TGroup(inner) => {
      let names = used_metavars(inner)
      let mut loop_num = 0
      let mut i = 0
      while i < names.length() {
        let n = captures_named(caps, names[i]).length()
        if n > loop_num {
          loop_num = n
        }
        i = i + 1
      }
      let out : Array[Token] = []
      let mut k = 0
      while k < loop_num {
        let iter_caps : Array[Capture] = []
        let mut j = 0
        while j < names.length() {
          let found = captures_named(caps, names[j])
          if found.length() == 1 {
            iter_caps.push(found[0])
          } else if found.length() == loop_num {
            iter_caps.push(found[k])
          } else if found.length() != 0 {
            self.fail("macro repetition arity mismatch for `" + names[j] + "`")
          }
          j = j + 1
        }
        let sub = self.splice(inner, iter_caps)
        let mut m = 0
        while m < sub.length() {
          out.push(sub[m])
          m = m + 1
        }
        k = k + 1
      }
      out
    }
    TBuiltIn => {
      let out : Array[Token] = []
      let mut i = 0
      while i < caps.length() {
        let mut j = 0
        while j < caps[i].toks.length() {
          let t = caps[i].toks[j]
          out.push(Token::{ kind: Str, text: t.text, span: t.span, })
          j = j + 1
        }
        i = i + 1
      }
      out
    }
  }
}

// ── expansion ───────────────────────────────────────────────────────────

///|
/// After a successful expansion, the consumed trailing newline is handed
/// back so callers can still use it as a separator (upstream behaviour).
fn Parser::give_back_endline(
  self : Parser,
  start : Int32,
  consumed : Int32,
) -> Int32 {
  let end = start + consumed
  if consumed > 1 && end <= self.toks.length() {
    if self.toks[end - 1].kind == EndLine &&
      (end >= self.toks.length() || self.toks[end].kind != EndLine) {
      return end - 1
    }
  }
  end
}

///|
fn Parser::try_expand_raw(self : Parser) -> Raw? raise ParseErr {
  if self.macro_depth >= macro_depth_limit() {
    self.fail("macro expansion is too deep")
  }
  let name = self.cur().text
  match lookup_rules(self.macros, name) {
    None => None
    Some(rules) => {
      let start = self.pos
      let mut i = 0
      let mut result : Raw? = None
      while i < rules.length() && result is None {
        self.pos = start + 1
        match self.attempt(p => p.match_one(rules[i].matcher)) {
          Some(caps) => {
            let consumed = self.pos - start
            let spliced = self.splice(rules[i].transcriber, caps)
            let child = Parser::{
              toks: spliced,
              pos: 0,
              furthest: 0,
              macros: self.macros,
              macro_depth: self.macro_depth + 1,
            }
            let expanded = child.p_raw()
            if child.pos < spliced.length() {
              self.fail("macro expansion left tokens")
            }
            self.pos = self.give_back_endline(start, consumed)
            result = Some(expanded)
          }
          None => self.pos = start
        }
        i = i + 1
      }
      result
    }
  }
}

///|
fn Parser::try_expand_decl(self : Parser) -> Decl? raise ParseErr {
  if self.macro_depth >= macro_depth_limit() {
    self.fail("macro expansion is too deep")
  }
  let name = self.cur().text
  match lookup_rules(self.macros, name) {
    None => None
    Some(rules) => {
      let start = self.pos
      let mut i = 0
      let mut result : Decl? = None
      while i < rules.length() && result is None {
        self.pos = start + 1
        match self.attempt(p => p.match_one(rules[i].matcher)) {
          Some(caps) => {
            let consumed = self.pos - start
            let spliced = self.splice(rules[i].transcriber, caps)
            let child = Parser::{
              toks: spliced,
              pos: 0,
              furthest: 0,
              macros: self.macros,
              macro_depth: self.macro_depth + 1,
            }
            let expanded = child.p_decl_plain()
            if child.pos < spliced.length() {
              self.fail("macro expansion left tokens")
            }
            self.pos = self.give_back_endline(start, consumed)
            result = Some(expanded)
          }
          None => self.pos = start
        }
        i = i + 1
      }
      result
    }
  }
}
