/// Recursive-descent parser for the Typort surface language.
///
/// Port of `src/L13a_hybrid/parser/mod.rs` and `ops.rs`. Backtracking uses
/// exceptions: every production may `raise ParseErr`, alternatives are tried
/// with `attempt` (which restores the position), and the deepest failure is
/// remembered in `furthest` so the final message points at the real culprit.

///|
/// Parser exception: message and token index.
pub(all) suberror ParseErr {
  ParseErr(String, Int32)
}

///|
/// Streaming token parser with backtracking state.
pub(all) struct Parser {
  toks : Array[Token]
  mut pos : Int32
  mut furthest : Int32
  /// Registered `macro_rules` (association list; upstream keeps a map).
  mut macros : Array[(String, Array[MacroRule])]
  /// Current nesting depth of macro expansion.
  mut macro_depth : Int32
}

///|
fn builtin_macros() -> Array[(String, Array[MacroRule])] {
  let empty_name = Spanned::{ span: Span::new(0, 0), text: "", }
  let rule = MacroRule::{
    matcher: MMetavar(empty_name, MFIdent),
    transcriber: TBuiltIn,
  }
  [("stringify", [rule])]
}

///|
/// Create a parser over a token stream.
pub fn Parser::new(toks : Array[Token]) -> Parser {
  { toks, pos: 0, furthest: 0, macros: builtin_macros(), macro_depth: 0, }
}

///|
fn dummy_token() -> Token {
  Token::{ kind: Eof, text: "", span: Span::new(0, 0), }
}

///|
fn Parser::peek(self : Parser) -> TokenKind {
  if self.pos < self.toks.length() {
    self.toks[self.pos].kind
  } else {
    Eof
  }
}

///|
fn Parser::peek_at(self : Parser, offset : Int32) -> TokenKind {
  let i = self.pos + offset
  if i >= 0 && i < self.toks.length() {
    self.toks[i].kind
  } else {
    Eof
  }
}

///|
fn Parser::cur(self : Parser) -> Token {
  if self.pos < self.toks.length() {
    self.toks[self.pos]
  } else {
    dummy_token()
  }
}

///|
fn Parser::at(self : Parser, kind : TokenKind) -> Bool {
  self.peek() == kind
}

///|
fn Parser::advance(self : Parser) -> Token {
  let t = self.cur()
  if self.pos < self.toks.length() {
    self.pos = self.pos + 1
  }
  t
}

///|
fn Parser::skip_endlines(self : Parser) -> Unit {
  while self.at(EndLine) {
    self.pos = self.pos + 1
  }
}

///|
fn Parser::mark_failure(self : Parser) -> Unit {
  if self.pos > self.furthest {
    self.furthest = self.pos
  }
}

///|
fn Parser::fail(self : Parser, msg : String) -> Unit raise ParseErr {
  self.mark_failure()
  raise ParseErr(msg, self.pos)
}

///|
/// Try a production; on failure restore the position and return `None`.
fn[A] Parser::attempt(self : Parser, f : (Parser) -> A raise ParseErr) -> A? {
  let save = self.pos
  Some(f(self)) catch {
    _ => {
      self.pos = save
      None
    }
  }
}

///|
fn spanned_of(t : Token) -> Spanned {
  { span: t.span, text: t.text, }
}

///|
fn empty_span() -> Span {
  Span::new(0, 0)
}

///|
/// Parse an unsigned decimal string, `None` if it is not one.
fn parse_decimal(s : String) -> Int32? {
  let cs = s.to_array()
  if cs.length() == 0 {
    return None
  }
  let mut acc = 0
  let mut i = 0
  while i < cs.length() {
    let d = code(cs[i]) - 48
    if d < 0 || d > 9 {
      return None
    }
    acc = acc * 10 + d
    i = i + 1
  }
  Some(acc)
}

///|
/// Decode a Verilog sized-literal payload (`h2A`, `b101`, `o17`, `d42`).
fn sized_lit_value(s : String) -> Int32? {
  let cs = s.to_array()
  if cs.length() == 0 {
    return None
  }
  let radix = match code(cs[0]) {
    104 | 72 => 16 // h / H
    100 | 68 => 10 // d / D
    98 | 66 => 2 // b / B
    111 | 79 => 8 // o / O
    _ => 0
  }
  if radix == 0 {
    return None
  }
  let mut acc = 0
  let mut i = 1
  while i < cs.length() {
    let c = code(cs[i])
    let d = if c >= 48 && c <= 57 {
      c - 48
    } else if c >= 97 && c <= 122 {
      c - 87
    } else if c >= 65 && c <= 90 {
      c - 55
    } else {
      return None
    }
    if d >= radix {
      return None
    }
    acc = acc * radix + d
    i = i + 1
  }
  Some(acc)
}

///|
/// Nat literal `n` desugars to `Nat.zero` / `Nat.succ` chain.
fn nat_literal(n : Int32, span : Span) -> Raw {
  let nat = Spanned::{ span, text: "Nat", }
  let mut acc = Raw::Obj(Raw::Var(nat), Spanned::{ span, text: "zero", })
  let mut i = 0
  while i < n {
    acc = Raw::App(
      Raw::Obj(Raw::Var(nat), Spanned::{ span, text: "succ", }),
      acc,
      Either::Icit(Icit::Expl),
    )
    i = i + 1
  }
  acc
}

///|
fn sized_literal(width : Int32, value : Int32, span : Span) -> Raw {
  let name = Raw::Var(Spanned::{ span, text: "sizedLit", })
  Raw::App(
    Raw::App(name, nat_literal(width, span), Either::Icit(Icit::Expl)),
    nat_literal(value, span),
    Either::Icit(Icit::Expl),
  )
}

///|
fn unescape(s : String) -> String {
  let cs = s.to_array()
  let sb = StringBuilder()
  let mut i = 0
  while i < cs.length() {
    if code(cs[i]) == 92 && i + 1 < cs.length() {
      let n = code(cs[i + 1])
      match n {
        110 => sb.write_char('\n') // n
        116 => sb.write_char('\t') // t
        114 => sb.write_char('\r') // r
        _ => sb.write_char(cs[i + 1])
      }
      i = i + 2
    } else {
      sb.write_char(cs[i])
      i = i + 1
    }
  }
  sb.to_string()
}

// ── binding power table (port of ops.rs) ────────────────────────────────

///|
fn prefix_bp(op : String) -> Int32? {
  match op {
    "!" | "~" | "-" | "&" | "|" | "^" => Some(30)
    _ => None
  }
}

///|
fn has_char(s : String, c : Char) -> Bool {
  let cs = s.to_array()
  let mut i = 0
  while i < cs.length() {
    if cs[i] == c {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn infix_bp(op : String) -> (Int32, Int32) {
  if op == "?" {
    return (4, 3)
  }
  if op == "+" || op == "-" {
    return (15, 16)
  }
  if op == "*" || op == "/" || op == "%" {
    return (17, 18)
  }
  if op == "::" {
    return (24, 23)
  }
  if op == "." {
    return (25, 26)
  }
  if has_char(op, ':') {
    return (2, 1)
  }
  if has_char(op, '*') || has_char(op, '/') || has_char(op, '%') {
    return (17, 18)
  }
  if has_char(op, '+') || has_char(op, '-') {
    return (15, 16)
  }
  if has_char(op, '=') || has_char(op, '<') || has_char(op, '>') {
    return (13, 14)
  }
  if has_char(op, '&') || has_char(op, '|') {
    return (11, 12)
  }
  if has_char(op, '^') {
    return (9, 10)
  }
  (7, 8)
}

// ── atoms ──────────────────────────────────────────────────────────────

///|
fn Parser::p_ident_atom(self : Parser) -> Raw raise ParseErr {
  if self.peek() != Ident {
    self.fail("expect identifier")
  }
  Raw::Var(spanned_of(self.advance()))
}

///|
fn Parser::p_type_atom(self : Parser) -> Raw raise ParseErr {
  if self.peek() != TypeKeyword {
    self.fail("expect `Type`")
  }
  self.pos = self.pos + 1
  if self.peek() != Num {
    self.fail("expect universe level")
  }
  let t = self.advance()
  let level = match parse_decimal(t.text) {
    Some(n) => n
    None => {
      self.fail("universe level is not a number")
      0
    }
  }
  Raw::U(level)
}

///|
fn Parser::p_this_atom(self : Parser) -> Raw raise ParseErr {
  if self.peek() != ThisKeyword {
    self.fail("expect `this`")
  }
  Raw::Var(Spanned::{ span: self.cur().span, text: "this", })
}

///|
fn Parser::p_hole_atom(self : Parser) -> Raw raise ParseErr {
  if self.peek() != Hole {
    self.fail("expect `_`")
  }
  self.pos = self.pos + 1
  Raw::Hole
}

///|
fn Parser::p_str_atom(self : Parser) -> Raw raise ParseErr {
  if self.peek() != Str {
    self.fail("expect string literal")
  }
  let t = self.advance()
  Raw::LiteralIntro(Spanned::{ span: t.span, text: unescape(t.text), })
}

///|
fn Parser::p_num_atom(self : Parser) -> Raw raise ParseErr {
  if self.peek() != Num {
    self.fail("expect number")
  }
  let t = self.cur()
  // Verilog sized literal: Num Op(') Ident(h2A)
  if self.peek_at(1) == Op && self.peek_at(2) == Ident {
    let op_tok = self.toks[self.pos + 1]
    let id_tok = self.toks[self.pos + 2]
    if op_tok.text == "'" {
      let width = match parse_decimal(t.text) {
        Some(n) => n
        None => {
          self.fail("sized literal width is not a number")
          0
        }
      }
      match sized_lit_value(id_tok.text) {
        Some(value) => {
          if width < 64 && width > 0 && value < 1 << width {
            self.pos = self.pos + 3
            return sized_literal(width, value, t.span)
          }
          self.fail(
            "sized literal " +
            width.to_string() +
            "'" +
            id_tok.text +
            " does not fit",
          )
        }
        None => self.fail("bad sized literal payload")
      }
    }
  }
  self.pos = self.pos + 1
  let n = match parse_decimal(t.text) {
    Some(n) => n
    None => {
      self.fail("cannot parse number " + t.text)
      0
    }
  }
  if n > nat_succ_chain_limit() {
    self.fail("number literal exceeds succ-chain limit")
  }
  nat_literal(n, t.span)
}

///|
fn nat_succ_chain_limit() -> Int32 {
  100000
}

///|
fn Parser::p_concat_atom(self : Parser) -> Raw raise ParseErr {
  if self.peek() != LCurly {
    self.fail("expect `{`")
  }
  let brace = self.cur()
  self.pos = self.pos + 1
  self.skip_endlines()
  let first = self.p_raw()
  self.skip_endlines()
  let mut acc = first
  while self.at(Comma) {
    self.pos = self.pos + 1
    let item = self.p_raw()
    acc = Raw::App(
      Raw::Obj(acc, Spanned::{ span: brace.span, text: "##", }),
      item,
      Either::Icit(Icit::Expl),
    )
    self.skip_endlines()
  }
  if self.peek() != RCurly {
    self.fail("expect `}`")
  }
  self.pos = self.pos + 1
  acc
}

///|
/// Tuple literal `(a, b, ...)` → `TupleN.mk a b`; a one-item group is
/// just the parenthesised expression.
fn Parser::p_paren_atom(self : Parser) -> Raw raise ParseErr {
  if self.peek() != LParen {
    self.fail("expect `(`")
  }
  let lparen = self.cur()
  self.pos = self.pos + 1
  let items : Array[Raw] = []
  while true {
    items.push(self.p_raw())
    if self.at(Comma) {
      self.pos = self.pos + 1
      if self.at(EndLine) {
        self.pos = self.pos + 1
      }
      continue
    }
    break
  }
  if self.peek() != RParen {
    self.fail("expect `)`")
  }
  let rparen_idx = self.pos
  self.pos = self.pos + 1
  if items.length() == 1 {
    return items[0]
  }
  let mk = Spanned::{
    span: Span::new(lparen.span.start, self.toks[rparen_idx].span.end),
    text: "Tuple" + items.length().to_string() + ".mk",
  }
  let mut acc : Raw = Raw::Var(mk)
  let mut i = 0
  while i < items.length() {
    acc = Raw::App(acc, items[i], Either::Icit(Icit::Expl))
    i = i + 1
  }
  acc
}

///|
fn Parser::p_atom1(self : Parser) -> Raw raise ParseErr {
  match self.attempt(p => p.p_ident_atom()) {
    Some(v) => return v
    None => ()
  }
  match self.attempt(p => p.p_type_atom()) {
    Some(v) => return v
    None => ()
  }
  match self.attempt(p => p.p_this_atom()) {
    Some(v) => return v
    None => ()
  }
  match self.attempt(p => p.p_hole_atom()) {
    Some(v) => return v
    None => ()
  }
  match self.attempt(p => p.p_str_atom()) {
    Some(v) => return v
    None => ()
  }
  match self.attempt(p => p.p_num_atom()) {
    Some(v) => return v
    None => ()
  }
  match self.attempt(p => p.p_concat_atom()) {
    Some(v) => return v
    None => ()
  }
  match self.attempt(p => p.p_paren_atom()) {
    Some(v) => return v
    None => ()
  }
  self.fail("expect atom")
  Raw::Hole
}

///|
fn Parser::p_atom(self : Parser) -> Raw raise ParseErr {
  let mut acc = self.p_atom1()
  while self.at(Dot) && self.peek_at(1) == Ident {
    let name = self.toks[self.pos + 1]
    self.pos = self.pos + 2
    acc = Raw::Obj(acc, spanned_of(name))
  }
  acc
}

///|
/// One application-argument group: `[implicit…]`, `(call, args)` or an atom.
fn Parser::p_arg(self : Parser) -> Array[(Either, Raw)] raise ParseErr {
  if self.at(LSquare) {
    self.pos = self.pos + 1
    let out : Array[(Either, Raw)] = []
    while true {
      // `[name = arg]` binds a named implicit argument.
      if self.peek() == Ident && self.peek_at(1) == Eq {
        let name = self.advance()
        self.pos = self.pos + 1
        let value = self.p_raw()
        out.push((Either::Name(spanned_of(name)), value))
      } else {
        let value = self.p_raw()
        out.push((Either::Icit(Icit::Impl), value))
      }
      if self.at(Comma) {
        self.pos = self.pos + 1
        continue
      }
      break
    }
    if self.peek() != RSquare {
      self.fail("expect `]`")
    }
    self.pos = self.pos + 1
    return out
  }
  if self.at(LParen) {
    self.pos = self.pos + 1
    let out : Array[(Either, Raw)] = []
    while true {
      out.push((Either::Icit(Icit::Expl), self.p_raw()))
      if self.at(Comma) {
        self.pos = self.pos + 1
        continue
      }
      break
    }
    if self.peek() != RParen {
      self.fail("expect `)`")
    }
    self.pos = self.pos + 1
    return out
  }
  let atom = self.p_atom()
  [(Either::Icit(Icit::Expl), atom)]
}

///|
fn fold_args(head : Raw, args : Array[(Either, Raw)]) -> Raw {
  let mut acc = head
  let mut i = 0
  while i < args.length() {
    let (icit, arg) = args[i]
    acc = Raw::App(acc, arg, icit)
    i = i + 1
  }
  acc
}

///|
fn Parser::p_spine(self : Parser) -> Raw raise ParseErr {
  let head = self.p_atom()
  let args : Array[(Either, Raw)] = []
  while true {
    match self.attempt(p => p.p_arg()) {
      Some(group) => {
        let mut i = 0
        while i < group.length() {
          args.push(group[i])
          i = i + 1
        }
      }
      None => break
    }
  }
  fold_args(head, args)
}

// ── binders, lambda and pi ─────────────────────────────────────────────

///|
fn Parser::p_bind(self : Parser) -> Spanned raise ParseErr {
  if self.peek() == Ident {
    return spanned_of(self.advance())
  }
  if self.peek() == Hole {
    let t = self.advance()
    return Spanned::{ span: t.span, text: "_", }
  }
  self.fail("expect binder")
  Spanned::{ span: empty_span(), text: "_", }
}

///|
fn Parser::p_lam_binder(self : Parser) -> (Spanned, Either) raise ParseErr {
  if self.at(LSquare) {
    self.pos = self.pos + 1
    // `[name = x]` binds the argument under a different name.
    if self.peek() == Ident && self.peek_at(1) == Eq {
      let name = self.advance()
      self.pos = self.pos + 1
      let target = self.p_bind()
      if self.peek() != RSquare {
        self.fail("expect `]`")
      }
      self.pos = self.pos + 1
      return (target, Either::Name(spanned_of(name)))
    }
    let target = self.p_bind()
    if self.peek() != RSquare {
      self.fail("expect `]`")
    }
    self.pos = self.pos + 1
    return (target, Either::Icit(Icit::Impl))
  }
  (self.p_bind(), Either::Icit(Icit::Expl))
}

///|
fn Parser::p_lam(self : Parser) -> Raw raise ParseErr {
  let binders : Array[(Spanned, Either)] = []
  while true {
    match self.attempt(p => p.p_lam_binder()) {
      Some(b) => binders.push(b)
      None => break
    }
  }
  if binders.length() == 0 {
    self.fail("expect lambda binder")
  }
  if self.peek() != DoubleArrow {
    self.fail("expect `=>`")
  }
  self.pos = self.pos + 1
  let mut body = self.p_raw()
  let mut i = binders.length() - 1
  while i >= 0 {
    let (name, icit) = binders[i]
    body = Raw::Lam(name, icit, body)
    i = i - 1
  }
  body
}

///|
fn Parser::p_pi_impl_binder(self : Parser) -> Array[Binder] raise ParseErr {
  if self.peek() != LSquare {
    self.fail("expect `[`")
  }
  self.pos = self.pos + 1
  let out : Array[Binder] = []
  while true {
    let name = self.p_bind()
    let ty = if self.at(Colon) {
      self.pos = self.pos + 1
      self.p_raw()
    } else {
      Raw::Hole
    }
    out.push(Binder::{ name, ty, icit: Icit::Impl, })
    if self.at(Comma) {
      self.pos = self.pos + 1
      continue
    }
    break
  }
  if self.peek() != RSquare {
    self.fail("expect `]`")
  }
  self.pos = self.pos + 1
  out
}

///|
fn Parser::p_pi_explicit_binder(self : Parser) -> Array[Binder] raise ParseErr {
  if self.peek() != LParen {
    self.fail("expect `(`")
  }
  self.pos = self.pos + 1
  let out : Array[Binder] = []
  while true {
    let name = self.p_bind()
    if self.peek() != Colon {
      self.fail("expect `:`")
    }
    self.pos = self.pos + 1
    let ty = self.p_raw()
    out.push(Binder::{ name, ty, icit: Icit::Expl, })
    if self.at(Comma) {
      self.pos = self.pos + 1
      self.skip_endlines()
      continue
    }
    break
  }
  if self.peek() != RParen {
    self.fail("expect `)`")
  }
  self.pos = self.pos + 1
  out
}

///|
fn Parser::p_pi_binder(self : Parser) -> Array[Binder] raise ParseErr {
  match self.attempt(p => p.p_pi_impl_binder()) {
    Some(b) => b
    None =>
      match self.attempt(p => p.p_pi_explicit_binder()) {
        Some(b) => b
        None => {
          self.fail("expect binder")
          []
        }
      }
  }
}

///|
fn Parser::p_pi(self : Parser) -> Raw raise ParseErr {
  let binders : Array[Binder] = []
  while true {
    match self.attempt(p => p.p_pi_binder()) {
      Some(group) => {
        let mut i = 0
        while i < group.length() {
          binders.push(group[i])
          i = i + 1
        }
      }
      None => break
    }
  }
  if binders.length() == 0 {
    self.fail("expect pi binder")
  }
  if self.peek() != Arrow {
    self.fail("expect `->`")
  }
  self.pos = self.pos + 1
  let mut acc = self.p_raw()
  let mut i = binders.length() - 1
  while i >= 0 {
    let b = binders[i]
    acc = Raw::Pi(b.name, b.icit, b.ty, acc)
    i = i - 1
  }
  acc
}

///|
fn Parser::fun_or_spine(self : Parser) -> Raw raise ParseErr {
  let spine = self.p_spine()
  if self.at(Arrow) {
    let arrow = self.cur()
    self.pos = self.pos + 1
    let cod = self.p_raw()
    return Raw::Pi(
      Spanned::{ span: arrow.span, text: "_", },
      Icit::Expl,
      spine,
      cod,
    )
  }
  spine
}

// ── operators ──────────────────────────────────────────────────────────

///|
fn Parser::p_expr(self : Parser) -> Raw raise ParseErr {
  self.expr_bp(0)
}

///|
fn Parser::expr_bp(self : Parser, min_bp : Int32) -> Raw raise ParseErr {
  let k0 = self.peek()
  let t0 = self.cur()
  let mut lhs : Raw = Raw::Hole
  if k0 == Op {
    match prefix_bp(t0.text) {
      Some(bp) => {
        self.pos = self.pos + 1
        let rhs = self.expr_bp(bp)
        let name = match t0.text {
          "-" => "neg"
          "~" => "not"
          "&" => "andR"
          "|" => "orR"
          "^" => "xorR"
          other => other
        }
        lhs = Raw::Obj(rhs, Spanned::{ span: t0.span, text: name, })
      }
      None => lhs = self.fun_or_spine()
    }
  } else {
    lhs = self.fun_or_spine()
  }
  while true {
    let k = self.peek()
    if k == LParen || k == LSquare {
      match self.attempt(p => p.p_arg()) {
        Some(group) => {
          lhs = fold_args(lhs, group)
          continue
        }
        None => break
      }
    }
    if k == Dot && self.peek_at(1) == Ident {
      let name = self.toks[self.pos + 1]
      self.pos = self.pos + 2
      lhs = Raw::Obj(lhs, spanned_of(name))
      continue
    }
    if k != Op {
      break
    }
    let op = self.cur()
    let (l_bp, r_bp) = infix_bp(op.text)
    if l_bp < min_bp {
      break
    }
    self.pos = self.pos + 1
    if op.text == "?" {
      let mid = self.expr_bp(0)
      if self.at(Colon) {
        self.pos = self.pos + 1
      }
      let rhs = self.expr_bp(r_bp)
      let mux = Raw::Obj(lhs, Spanned::{ span: op.span, text: "mux", })
      lhs = Raw::App(
        Raw::App(mux, mid, Either::Icit(Icit::Expl)),
        rhs,
        Either::Icit(Icit::Expl),
      )
      continue
    }
    let rhs = self.expr_bp(r_bp)
    lhs = Raw::App(
      Raw::Obj(lhs, Spanned::{ span: op.span, text: op.text, }),
      rhs,
      Either::Icit(Icit::Expl),
    )
  }
  lhs
}

// ── let, match, new, patterns ──────────────────────────────────────────

///|
fn Parser::p_tuple_lhs(self : Parser) -> Array[Spanned] raise ParseErr {
  if self.peek() != LParen {
    self.fail("expect `(`")
  }
  self.pos = self.pos + 1
  let out : Array[Spanned] = []
  while true {
    out.push(self.p_bind())
    if self.at(Comma) {
      self.pos = self.pos + 1
      self.skip_endlines()
      continue
    }
    break
  }
  if self.peek() != RParen {
    self.fail("expect `)`")
  }
  self.pos = self.pos + 1
  out
}

///|
fn Parser::p_let(self : Parser) -> Raw raise ParseErr {
  if self.peek() != LetKeyword {
    self.fail("expect `let`")
  }
  let let_kw = self.advance()
  let tuple_lhs = self.attempt(p => p.p_tuple_lhs())
  let mut simple : Spanned = Spanned::{ span: let_kw.span, text: "_", }
  if tuple_lhs is None {
    simple = self.p_bind()
  }
  let ann = if self.at(Colon) {
    self.pos = self.pos + 1
    self.skip_endlines()
    Some(self.p_raw())
  } else {
    None
  }
  if self.peek() != Eq {
    self.fail("expect `=`")
  }
  self.pos = self.pos + 1
  self.skip_endlines()
  let value = self.p_raw()
  if self.peek() != Semi {
    self.fail("expect `;`")
  }
  self.pos = self.pos + 1
  self.skip_endlines()
  let body = self.p_raw()
  match tuple_lhs {
    Some(names) => {
      let tmp = "_tk" + let_kw.span.start.to_string()
      let mut out = body
      let mut i = names.length() - 1
      while i >= 0 {
        let proj = Raw::Obj(
          Raw::Var(Spanned::{ span: let_kw.span, text: tmp, }),
          Spanned::{ span: names[i].span, text: "_" + (i + 1).to_string(), },
        )
        out = Raw::Let(names[i], Raw::Hole, proj, out)
        i = i - 1
      }
      Raw::Let(
        Spanned::{ span: let_kw.span, text: tmp, },
        match ann {
          Some(a) => a
          None => Raw::Hole
        },
        value,
        out,
      )
    }
    None =>
      Raw::Let(
        simple,
        match ann {
          Some(a) => a
          None => Raw::Hole
        },
        value,
        body,
      )
  }
}

///|
fn Parser::p_match(self : Parser) -> Raw raise ParseErr {
  if self.peek() != MatchKeyword {
    self.fail("expect `match`")
  }
  self.pos = self.pos + 1
  let scrutinee = self.p_raw()
  if self.peek() != LCurly {
    self.fail("expect `{`")
  }
  self.pos = self.pos + 1
  let arms : Array[MatchArm] = []
  while true {
    if self.at(CaseKeyword) {
      self.pos = self.pos + 1
      let pat = self.p_pattern()
      if self.peek() != DoubleArrow {
        self.fail("expect `=>`")
      }
      self.pos = self.pos + 1
      let body = self.p_def_body()
      arms.push(MatchArm::{ pat, body, })
      if self.at(EndLine) {
        self.skip_endlines()
        continue
      }
      break
    }
    break
  }
  if self.peek() != RCurly {
    self.fail("expect `}`")
  }
  self.pos = self.pos + 1
  Raw::Match(scrutinee, arms)
}

///|
fn Parser::p_new(self : Parser) -> Raw raise ParseErr {
  if self.peek() != NewKeyword {
    self.fail("expect `new`")
  }
  self.pos = self.pos + 1
  if self.peek() != Ident {
    self.fail("expect constructor name")
  }
  let name = self.advance()
  if self.peek() != LParen {
    self.fail("expect `(`")
  }
  self.pos = self.pos + 1
  let args : Array[Raw] = []
  if !self.at(RParen) {
    while true {
      args.push(self.p_raw())
      if self.at(Comma) {
        self.pos = self.pos + 1
        continue
      }
      break
    }
  }
  if self.peek() != RParen {
    self.fail("expect `)`")
  }
  self.pos = self.pos + 1
  let mut head = Raw::Var(Spanned::{ span: name.span, text: name.text + ".mk", })
  let mut i = 0
  while i < args.length() {
    head = Raw::App(head, args[i], Either::Icit(Icit::Expl))
    i = i + 1
  }
  while self.at(Dot) && self.peek_at(1) == Ident {
    let field = self.toks[self.pos + 1]
    self.pos = self.pos + 2
    head = Raw::Obj(head, spanned_of(field))
  }
  head
}

///|
fn Parser::p_pattern(self : Parser) -> Pattern raise ParseErr {
  // struct sugar first: `Name { p1, p2 }` → `Name.mk(p1, p2)`.
  match self.attempt(p => p.p_struct_pattern()) {
    Some(v) => return v
    None => ()
  }
  match self.attempt(p => p.p_con_pattern()) {
    Some(v) => return v
    None => ()
  }
  if self.at(Hole) {
    let t = self.advance()
    return Pattern::Any(t.span, Icit::Expl)
  }
  match self.attempt(p => p.p_tuple_pattern()) {
    Some(v) => return v
    None => ()
  }
  self.fail("expect pattern")
  Pattern::Any(empty_span(), Icit::Expl)
}

///|
fn Parser::p_struct_pattern(self : Parser) -> Pattern raise ParseErr {
  if self.peek() != Ident {
    self.fail("expect constructor")
  }
  let name_tok = self.advance()
  let name = Spanned::{ span: name_tok.span, text: name_tok.text + ".mk", }
  if self.peek() != LCurly {
    self.fail("expect `{`")
  }
  self.pos = self.pos + 1
  let subs : Array[Pattern] = []
  if !self.at(RCurly) {
    while true {
      subs.push(self.p_pattern())
      if self.at(Comma) {
        self.pos = self.pos + 1
        continue
      }
      break
    }
  }
  if self.peek() != RCurly {
    self.fail("expect `}`")
  }
  self.pos = self.pos + 1
  Pattern::Con(name, subs, Icit::Expl)
}

///|
fn Parser::p_con_pattern(self : Parser) -> Pattern raise ParseErr {
  if self.peek() != Ident {
    self.fail("expect constructor")
  }
  let name = spanned_of(self.advance())
  let subs : Array[Pattern] = []
  while true {
    if self.at(LParen) {
      self.pos = self.pos + 1
      if !self.at(RParen) {
        while true {
          subs.push(self.p_pattern())
          if self.at(Comma) {
            self.pos = self.pos + 1
            continue
          }
          break
        }
      }
      if self.peek() != RParen {
        self.fail("expect `)`")
      }
      self.pos = self.pos + 1
      continue
    }
    if self.at(LSquare) {
      self.pos = self.pos + 1
      while true {
        if self.peek() == Ident && self.peek_at(1) == Eq {
          let n = self.advance()
          self.pos = self.pos + 1
          let inner = self.p_pattern()
          subs.push(Pattern::Named(spanned_of(n), inner))
        } else {
          subs.push(self.p_pattern().to_impl())
        }
        if self.at(Comma) {
          self.pos = self.pos + 1
          continue
        }
        break
      }
      if self.peek() != RSquare {
        self.fail("expect `]`")
      }
      self.pos = self.pos + 1
      continue
    }
    break
  }
  Pattern::Con(name, subs, Icit::Expl)
}

///|
fn Parser::p_tuple_pattern(self : Parser) -> Pattern raise ParseErr {
  if self.peek() != LParen {
    self.fail("expect `(`")
  }
  let lparen = self.cur()
  self.pos = self.pos + 1
  let pats : Array[Pattern] = []
  while true {
    pats.push(self.p_pattern())
    if self.at(Comma) {
      self.pos = self.pos + 1
      self.skip_endlines()
      continue
    }
    break
  }
  if self.peek() != RParen {
    self.fail("expect `)`")
  }
  let rparen_idx = self.pos
  self.pos = self.pos + 1
  if pats.length() == 1 {
    return pats[0]
  }
  let name = Spanned::{
    span: Span::new(lparen.span.start, self.toks[rparen_idx].span.end),
    text: "Tuple" + pats.length().to_string() + ".mk",
  }
  Pattern::Con(name, pats, Icit::Expl)
}

///|
fn Pattern::to_impl(self : Pattern) -> Pattern {
  match self {
    Pattern::Any(s, _) => Pattern::Any(s, Icit::Impl)
    Pattern::Con(n, subs, _) => Pattern::Con(n, subs, Icit::Impl)
    Pattern::Named(n, p) => Pattern::Named(n, p.to_impl())
  }
}

// ── entry productions ──────────────────────────────────────────────────

///|
fn Parser::p_raw(self : Parser) -> Raw raise ParseErr {
  // Macros expand before anything else, exactly as upstream.
  match self.try_expand_raw() {
    Some(v) => return v
    None => ()
  }
  match self.attempt(p => p.p_lam()) {
    Some(v) => return v
    None => ()
  }
  match self.attempt(p => p.p_let()) {
    Some(v) => return v
    None => ()
  }
  match self.attempt(p => p.p_pi()) {
    Some(v) => return v
    None => ()
  }
  match self.attempt(p => p.p_expr()) {
    Some(v) => return v
    None => ()
  }
  match self.attempt(p => p.p_match()) {
    Some(v) => return v
    None => ()
  }
  match self.attempt(p => p.p_new()) {
    Some(v) => return v
    None => ()
  }
  self.fail("expect expression")
  Raw::Hole
}

///|
priv enum BlockItem {
  BLet(Spanned, Raw)
  BExpr(Raw)
}

///|
fn Parser::p_block(self : Parser) -> Raw raise ParseErr {
  let brace = self.cur()
  self.pos = self.pos + 1
  let items : Array[BlockItem] = []
  while true {
    self.skip_endlines()
    if self.at(RCurly) {
      self.pos = self.pos + 1
      break
    }
    if self.peek() == Eof {
      self.fail("unexpected end of file in block")
    }
    if self.at(LetKeyword) {
      self.pos = self.pos + 1
      self.skip_endlines()
      let name = self.p_bind()
      self.skip_endlines()
      if self.at(Colon) {
        self.pos = self.pos + 1
        let _ty = self.p_expr()
        self.skip_endlines()
      }
      if self.peek() != Eq {
        self.fail("expect `=`")
      }
      self.pos = self.pos + 1
      self.skip_endlines()
      let value = self.p_expr()
      self.skip_endlines()
      if self.at(Semi) {
        self.pos = self.pos + 1
        self.skip_endlines()
      }
      items.push(BlockItem::BLet(name, value))
      continue
    }
    let mut e = self.p_expr()
    self.skip_endlines()
    if self.at(AssignEq) {
      let op = self.cur()
      self.pos = self.pos + 1
      let rhs = self.p_expr()
      self.skip_endlines()
      e = Raw::App(
        Raw::Obj(e, Spanned::{ span: op.span, text: ":=", }),
        rhs,
        Either::Icit(Icit::Expl),
      )
    }
    if self.at(Semi) {
      self.pos = self.pos + 1
      self.skip_endlines()
    }
    if self.at(RCurly) {
      self.pos = self.pos + 1
      items.push(BlockItem::BExpr(e))
      break
    }
    items.push(BlockItem::BExpr(e))
  }
  // Fold the item list into nested `let`s; the last item is the block value.
  if items.length() == 0 {
    return Raw::Hole
  }
  let last = items[items.length() - 1]
  let mut acc = match last {
    BlockItem::BExpr(e) => e
    BlockItem::BLet(name, value) =>
      Raw::Let(name, Raw::Hole, value, Raw::Var(name))
  }
  let mut i = items.length() - 2
  while i >= 0 {
    acc = match items[i] {
      BlockItem::BLet(name, value) => Raw::Let(name, Raw::Hole, value, acc)
      BlockItem::BExpr(e) =>
        Raw::Let(Spanned::{ span: brace.span, text: "_", }, Raw::Hole, e, acc)
    }
    i = i - 1
  }
  acc
}

///|
fn Parser::p_def_body(self : Parser) -> Raw raise ParseErr {
  // A leading `{` may start a statement block *or* a Verilog concat atom
  // (`def f = {a, b}`): try the block, and fall back to an expression if the
  // block parse fails. Upstream does exactly this.
  let start = self.pos
  self.skip_endlines()
  if self.at(LCurly) {
    match self.attempt(p => p.p_block()) {
      Some(v) => return v
      None => ()
    }
    self.pos = start
  }
  if self.at(EndLine) {
    self.pos = self.pos + 1
  }
  self.p_raw()
}

// ── declarations ───────────────────────────────────────────────────────

///|
fn Parser::p_derive_attr(self : Parser) -> Array[Spanned] raise ParseErr {
  if !(self.peek() == Op && self.cur().text == "#") {
    self.fail("expect `#`")
  }
  self.pos = self.pos + 1
  if self.peek() != LSquare {
    self.fail("expect `[`")
  }
  self.pos = self.pos + 1
  if !(self.peek() == Ident && self.cur().text == "derive") {
    self.fail("expect `derive`")
  }
  self.pos = self.pos + 1
  if self.peek() != LParen {
    self.fail("expect `(`")
  }
  self.pos = self.pos + 1
  let traits : Array[Spanned] = []
  while true {
    if self.peek() != Ident {
      self.fail("expect derived trait name")
    }
    traits.push(spanned_of(self.advance()))
    if self.at(Comma) {
      self.pos = self.pos + 1
      continue
    }
    break
  }
  if self.peek() != RParen {
    self.fail("expect `)`")
  }
  self.pos = self.pos + 1
  if self.peek() != RSquare {
    self.fail("expect `]`")
  }
  self.pos = self.pos + 1
  traits
}

///|
fn Parser::p_params(self : Parser) -> Array[Binder] {
  let out : Array[Binder] = []
  while true {
    match self.attempt(p => p.p_pi_binder()) {
      Some(group) => {
        let mut i = 0
        while i < group.length() {
          out.push(group[i])
          i = i + 1
        }
      }
      None => break
    }
  }
  out
}

///|
fn Parser::p_def(self : Parser) -> Decl raise ParseErr {
  if self.peek() != DefKeyword {
    self.fail("expect `def`")
  }
  self.pos = self.pos + 1
  let name = if self.at(Ident) || self.at(Op) {
    spanned_of(self.advance())
  } else {
    self.fail("expect function name")
    Spanned::{ span: empty_span(), text: "_", }
  }
  let params = self.p_params()
  let ret = if self.at(Colon) {
    self.pos = self.pos + 1
    self.skip_endlines()
    Some(self.p_raw())
  } else {
    None
  }
  let where_clause = self.attempt(p => p.p_where_clause())
  if self.peek() != Eq {
    self.fail("expect `=`")
  }
  self.pos = self.pos + 1
  let body = self.p_def_body()
  let out_params : Array[Binder] = []
  let mut i = 0
  while i < params.length() {
    out_params.push(params[i])
    i = i + 1
  }
  match where_clause {
    Some(items) => {
      let mut j = 0
      while j < items.length() {
        let item = items[j]
        let mut k = 0
        while k < item.bounds.length() {
          let bound = item.bounds[k]
          // Trait bound becomes an implicit parameter named after the trait
          // and the constrained type (upstream naming).
          let trait_name = trait_head(bound)
          let inst_name = "_" + trait_name.to_lower() + item.name.text
          let mut app = Raw::App(
            Raw::Var(Spanned::{ span: item.name.span, text: trait_name, }),
            Raw::Var(item.name),
            Either::Icit(Icit::Impl),
          )
          let arg_list = app_arguments(bound)
          let mut m = arg_list.length() - 1
          while m >= 0 {
            app = Raw::App(app, arg_list[m], Either::Icit(Icit::Impl))
            m = m - 1
          }
          out_params.push(Binder::{
            name: Spanned::{ span: item.name.span, text: inst_name, },
            ty: app,
            icit: Icit::Impl,
          })
          k = k + 1
        }
        j = j + 1
      }
    }
    None => ()
  }
  Decl::Def(DefDecl::{
    name,
    params: out_params,
    ret_type: match ret {
      Some(r) => r
      None => Raw::Hole
    },
    body,
  })
}

///|
/// Head name of a `where` bound: `Trait` or `Trait a b`.
fn trait_head(r : Raw) -> String {
  let mut cur = r
  let mut out = ""
  let mut done = false
  while !done {
    match cur {
      Raw::Var(v) => {
        out = v.text
        done = true
      }
      Raw::App(head, _, _) => cur = head
      _ => done = true
    }
  }
  out
}

///|
/// Explicit arguments of a `where` bound, in application order.
fn app_arguments(r : Raw) -> Array[Raw] {
  let args : Array[Raw] = []
  let mut cur = r
  while true {
    match cur {
      Raw::App(head, arg, _) => {
        args.push(arg)
        cur = head
      }
      _ => break
    }
  }
  // The array is currently reversed.
  let out : Array[Raw] = []
  let mut i = args.length() - 1
  while i >= 0 {
    out.push(args[i])
    i = i - 1
  }
  out
}

///|
priv struct WhereItem {
  name : Spanned
  bounds : Array[Raw]
}

///|
fn Parser::p_where_clause(self : Parser) -> Array[WhereItem] raise ParseErr {
  if self.peek() != WhereKeyword {
    self.fail("expect `where`")
  }
  self.pos = self.pos + 1
  let items : Array[WhereItem] = []
  while true {
    self.skip_endlines()
    if self.peek() != Ident {
      self.fail("expect type name in `where`")
    }
    let type_name = spanned_of(self.advance())
    self.skip_endlines()
    if self.peek() != Colon {
      self.fail("expect `:` in `where`")
    }
    self.pos = self.pos + 1
    let bounds : Array[Raw] = []
    while true {
      self.skip_endlines()
      bounds.push(self.p_raw())
      self.skip_endlines()
      if !self.at(Comma) {
        break
      }
      let after = self.pos + 1
      // `, Ident :` starts the next constraint item.
      let new_item = after + 1 < self.toks.length() &&
        self.toks[after].kind == Ident &&
        self.toks[after + 1].kind == Colon
      self.pos = self.pos + 1
      if new_item {
        break
      }
    }
    items.push(WhereItem::{ name: type_name, bounds, })
    if self.at(WhereKeyword) {
      self.pos = self.pos + 1
      continue
    }
    break
  }
  items
}

///|
fn Parser::p_print(self : Parser) -> Decl raise ParseErr {
  if self.peek() != PrintlnKeyword {
    self.fail("expect `println`")
  }
  self.pos = self.pos + 1
  Decl::Println(self.p_raw())
}

///|
fn Parser::p_enum(self : Parser) -> Decl raise ParseErr {
  if self.peek() != EnumKeyword {
    self.fail("expect `enum`")
  }
  self.pos = self.pos + 1
  if self.peek() != Ident {
    self.fail("expect enum name")
  }
  let name = spanned_of(self.advance())
  let params = self.p_params()
  if self.peek() != LCurly {
    self.fail("expect `{`")
  }
  self.pos = self.pos + 1
  self.skip_endlines()
  let cases : Array[EnumCase] = []
  if !self.at(RCurly) {
    while true {
      if self.peek() != Ident {
        self.fail("expect case name")
      }
      let case_name = spanned_of(self.advance())
      let args = self.p_params()
      let ret = if self.at(Arrow) {
        self.pos = self.pos + 1
        Some(self.p_raw())
      } else {
        None
      }
      cases.push(EnumCase::{ name: case_name, args, ret, })
      if self.at(EndLine) {
        self.skip_endlines()
        if self.at(RCurly) {
          break
        }
        continue
      }
      break
    }
  }
  if self.peek() != RCurly {
    self.fail("expect `}`")
  }
  self.pos = self.pos + 1
  Decl::Enum(EnumDecl::{ name, params, cases, })
}

///|
fn Parser::p_struct(self : Parser) -> Decl raise ParseErr {
  if self.peek() != StructKeyword {
    self.fail("expect `struct`")
  }
  self.pos = self.pos + 1
  if self.peek() != Ident {
    self.fail("expect struct name")
  }
  let name_tok = self.advance()
  let name = spanned_of(name_tok)
  // Struct parameters are implicit (`struct P[A: U]`).
  let params = self.p_params()
  if self.peek() != LCurly {
    self.fail("expect `{`")
  }
  self.pos = self.pos + 1
  self.skip_endlines()
  let fields : Array[Binder] = []
  if !self.at(RCurly) {
    while true {
      if self.peek() != Ident {
        self.fail("expect field name")
      }
      let field = spanned_of(self.advance())
      if self.peek() != Colon {
        self.fail("expect `:`")
      }
      self.pos = self.pos + 1
      let ty = self.p_raw()
      fields.push(Binder::{ name: field, ty, icit: Icit::Expl, })
      if self.at(EndLine) {
        self.skip_endlines()
        if self.at(RCurly) {
          break
        }
        continue
      }
      break
    }
  }
  if self.peek() != RCurly {
    self.fail("expect `}`")
  }
  self.pos = self.pos + 1
  // Desugar to a single-constructor enum named `Name.mk`.
  let case_name = Spanned::{ span: name.span, text: name.text + ".mk", }
  Decl::Enum(EnumDecl::{
    name,
    params,
    cases: [EnumCase::{ name: case_name, args: fields, ret: None, }],
  })
}

// ── trait / class / impl (upstream mod.rs 1261-1518) ────────────────────

///|
priv enum TraitItem {
  TMethod(Spanned, Array[Binder], Raw, Raw?)
  TAssoc(Spanned, Raw?)
}

///|
priv enum ImplItem {
  IMethod(Decl)
  IAssoc(Spanned, Raw?)
  IStatic(Decl)
}

///|
fn Parser::p_ident_spanned(self : Parser) -> Spanned raise ParseErr {
  if self.peek() != Ident {
    self.fail("expect identifier")
  }
  spanned_of(self.advance())
}

///|
/// Optional leading `[params]` group (implicit binders only).
fn Parser::p_optional_impl_params(self : Parser) -> Array[Binder] {
  match self.attempt(p => p.p_pi_impl_binder()) {
    Some(b) => b
    None => []
  }
}

///|
/// Consume one or more item separators (`;` / newline); report whether any.
fn Parser::p_item_separator(self : Parser) -> Bool {
  let mut saw = false
  while self.at(Semi) || self.at(EndLine) {
    self.pos = self.pos + 1
    saw = true
  }
  saw
}

///|
fn Parser::skip_balanced_squares(self : Parser) -> Unit {
  let mut depth = 0
  let mut done = false
  while !done && self.pos < self.toks.length() {
    let k = self.peek()
    if k == LSquare {
      depth = depth + 1
    } else if k == RSquare {
      depth = depth - 1
    }
    self.pos = self.pos + 1
    if depth <= 0 {
      done = true
    }
  }
}

///|
/// `[a, b, ...]` argument list (`[ ]` allowed).
fn Parser::p_bracket_args(self : Parser) -> Array[Raw] raise ParseErr {
  if self.peek() != LSquare {
    self.fail("expect `[`")
  }
  self.pos = self.pos + 1
  let out : Array[Raw] = []
  if !self.at(RSquare) {
    while true {
      out.push(self.p_raw())
      if self.at(Comma) {
        self.pos = self.pos + 1
        continue
      }
      break
    }
  }
  if self.peek() != RSquare {
    self.fail("expect `]`")
  }
  self.pos = self.pos + 1
  out
}

///|
/// Soft variant: a broken argument list yields no arguments instead of
/// failing the whole `impl` (upstream `square_cut` behaviour).
fn Parser::p_bracket_args_soft(self : Parser) -> Array[Raw] {
  match self.attempt(p => p.p_bracket_args()) {
    Some(v) => v
    None => {
      if self.at(LSquare) {
        self.skip_balanced_squares()
      }
      []
    }
  }
}

///|
fn Parser::p_trait_item(self : Parser) -> TraitItem raise ParseErr {
  if self.at(DefKeyword) {
    self.pos = self.pos + 1
    let name = if self.at(Ident) || self.at(Op) {
      spanned_of(self.advance())
    } else {
      self.fail("expect method name")
      Spanned::{ span: empty_span(), text: "_", }
    }
    let params = self.p_params()
    if self.peek() != Colon {
      self.fail("expect `:` after method parameters")
    }
    self.pos = self.pos + 1
    let ret = self.p_raw()
    let body = if self.at(Eq) {
      self.pos = self.pos + 1
      Some(self.p_raw())
    } else {
      None
    }
    return TraitItem::TMethod(name, params, ret, body)
  }
  // Associated type: `type Elem [= default]` (upstream matches any leading
  // identifier, so `type` is not a keyword there either).
  let _kw = self.p_ident_spanned()
  let name = self.p_ident_spanned()
  let default = if self.at(Eq) {
    self.pos = self.pos + 1
    Some(self.p_raw())
  } else {
    None
  }
  TraitItem::TAssoc(name, default)
}

///|
fn Parser::p_trait_def(self : Parser) -> Decl raise ParseErr {
  if self.peek() != TraitKeyword {
    self.fail("expect `trait`")
  }
  self.pos = self.pos + 1
  let name = self.p_ident_spanned()
  // Supertraits: `trait Sub: Base + Other`.
  let supers : Array[Spanned] = []
  if self.at(Colon) {
    self.pos = self.pos + 1
    supers.push(self.p_ident_spanned())
    while self.at(Op) && self.cur().text == "+" {
      self.pos = self.pos + 1
      supers.push(self.p_ident_spanned())
    }
  }
  let params = self.p_optional_impl_params()
  if self.peek() != LCurly {
    self.fail("expect `{`")
  }
  self.pos = self.pos + 1
  self.skip_endlines()
  let items : Array[TraitItem] = []
  if !self.at(RCurly) {
    while true {
      items.push(self.p_trait_item())
      if !self.p_item_separator() {
        break
      }
      if self.at(RCurly) {
        break
      }
    }
  }
  if self.peek() != RCurly {
    self.fail("expect `}`")
  }
  self.pos = self.pos + 1
  // Associated types desugar to trailing implicit parameters
  // `[Elem : outParam (Type 0)]`.
  let methods : Array[TraitMethod] = []
  let assoc_defaults : Array[AssocDef] = []
  let out_params : Array[Binder] = []
  let mut i = 0
  while i < params.length() {
    out_params.push(params[i])
    i = i + 1
  }
  let mut j = 0
  while j < items.length() {
    match items[j] {
      TraitItem::TMethod(n, ps, ret, body) =>
        methods.push(TraitMethod::{
          name: n,
          params: ps,
          ret,
          default_body: body,
        })
      TraitItem::TAssoc(n, d) => {
        let out_param = Raw::App(
          Raw::Var(Spanned::{ span: n.span, text: "outParam", }),
          Raw::U(0),
          Either::Icit(Icit::Expl),
        )
        out_params.push(Binder::{ name: n, ty: out_param, icit: Icit::Impl, })
        assoc_defaults.push(AssocDef::{ name: n.text, default: d, })
      }
    }
    j = j + 1
  }
  Decl::Trait(TraitDecl::{
    name,
    supertraits: supers,
    assoc_defaults,
    params: out_params,
    methods,
  })
}

///|
fn Parser::p_class_field(self : Parser) -> ClassItem raise ParseErr {
  if self.peek() != LetKeyword {
    self.fail("expect `let`")
  }
  self.pos = self.pos + 1
  let name = self.p_ident_spanned()
  let ty = if self.at(Colon) {
    self.pos = self.pos + 1
    Some(self.p_raw())
  } else {
    None
  }
  if self.peek() != Eq {
    self.fail("expect `=`")
  }
  self.pos = self.pos + 1
  let value = self.p_raw()
  ClassItem::Field(name, ty, value)
}

///|
fn Parser::p_static_def(self : Parser) -> Decl raise ParseErr {
  if self.peek() != Ident {
    self.fail("expect `static`")
  }
  self.pos = self.pos + 1
  self.p_def()
}

///|
fn Parser::p_class_item(self : Parser) -> ClassItem raise ParseErr {
  match self.attempt(p => p.p_class_field()) {
    Some(v) => return v
    None => ()
  }
  match self.attempt(p => p.p_def()) {
    Some(d) => return ClassItem::Method(d, false)
    None => ()
  }
  match self.attempt(p => p.p_static_def()) {
    Some(d) => return ClassItem::Method(d, true)
    None => ()
  }
  let lhs = self.p_expr()
  if self.at(AssignEq) {
    let op = self.cur()
    self.pos = self.pos + 1
    let rhs = self.p_expr()
    return ClassItem::Stmt(
      Raw::App(
        Raw::Obj(lhs, Spanned::{ span: op.span, text: ":=", }),
        rhs,
        Either::Icit(Icit::Expl),
      ),
    )
  }
  ClassItem::Stmt(lhs)
}

///|
fn Parser::p_class_trait(self : Parser) -> ClassTrait raise ParseErr {
  let name = self.p_ident_spanned()
  let args = if self.at(LSquare) {
    self.pos = self.pos + 1
    let out : Array[Raw] = []
    if !self.at(RSquare) {
      while true {
        out.push(self.p_raw())
        if self.at(Comma) {
          self.pos = self.pos + 1
          continue
        }
        break
      }
    }
    if self.peek() != RSquare {
      self.fail("expect `]`")
    }
    self.pos = self.pos + 1
    out
  } else {
    []
  }
  ClassTrait::{ name, args, }
}

///|
fn Parser::p_class(self : Parser) -> Decl raise ParseErr {
  if self.peek() != ClassKeyword {
    self.fail("expect `class`")
  }
  self.pos = self.pos + 1
  let name = self.p_ident_spanned()
  let params = self.p_optional_impl_params()
  let traits : Array[ClassTrait] = []
  if self.at(ImplKeyword) {
    self.pos = self.pos + 1
    traits.push(self.p_class_trait())
    while self.at(Comma) {
      self.pos = self.pos + 1
      traits.push(self.p_class_trait())
    }
  }
  if self.peek() != LCurly {
    self.fail("expect `{`")
  }
  self.pos = self.pos + 1
  self.skip_endlines()
  let items : Array[ClassItem] = []
  if !self.at(RCurly) {
    while true {
      items.push(self.p_class_item())
      if !self.p_item_separator() {
        break
      }
      if self.at(RCurly) {
        break
      }
    }
  }
  if self.peek() != RCurly {
    self.fail("expect `}`")
  }
  self.pos = self.pos + 1
  Decl::Class(ClassDecl::{ name, params, traits, items, })
}

///|
fn Parser::p_impl_item(self : Parser) -> ImplItem raise ParseErr {
  match self.attempt(p => p.p_def()) {
    Some(d) => return ImplItem::IMethod(d)
    None => ()
  }
  // Associated type assignment: `type Elem = X`.
  match self.attempt(p => p.p_assoc_assign()) {
    Some(a) => return ImplItem::IAssoc(a.0, a.1)
    None => ()
  }
  let d = self.p_static_def()
  ImplItem::IStatic(d)
}

///|
fn Parser::p_assoc_assign(self : Parser) -> (Spanned, Raw?) raise ParseErr {
  let _kw = self.p_ident_spanned()
  let name = self.p_ident_spanned()
  let value = if self.at(Eq) {
    self.pos = self.pos + 1
    Some(self.p_raw())
  } else {
    None
  }
  (name, value)
}

///|
fn Parser::p_impl_body(
  self : Parser,
) -> (Array[Decl], Array[AssocDef], Array[Decl]) raise ParseErr {
  if self.peek() != LCurly {
    self.fail("expect `{`")
  }
  self.pos = self.pos + 1
  self.skip_endlines()
  let methods : Array[Decl] = []
  let assoc : Array[AssocDef] = []
  let statics : Array[Decl] = []
  if !self.at(RCurly) {
    while true {
      match self.p_impl_item() {
        ImplItem::IMethod(d) => methods.push(d)
        ImplItem::IAssoc(n, v) =>
          assoc.push(AssocDef::{ name: n.text, default: v, })
        ImplItem::IStatic(d) => statics.push(d)
      }
      if !self.p_item_separator() {
        break
      }
      if self.at(RCurly) {
        break
      }
    }
  }
  if self.peek() != RCurly {
    self.fail("expect `}`")
  }
  self.pos = self.pos + 1
  (methods, assoc, statics)
}

///|
fn Parser::p_impl_for_form(self : Parser) -> Decl raise ParseErr {
  if self.peek() != ImplKeyword {
    self.fail("expect `impl`")
  }
  self.pos = self.pos + 1
  let params = self.p_optional_impl_params()
  let trait_name = self.p_ident_spanned()
  let trait_params = self.p_bracket_args_soft()
  if self.peek() != ForKeyword {
    self.fail("expect `for`")
  }
  self.pos = self.pos + 1
  let name = self.p_raw()
  let (methods, assoc, statics) = self.p_impl_body()
  Decl::Impl(ImplDecl::{
    name,
    params,
    trait_name,
    trait_params,
    methods,
    assoc,
    statics,
    from_class: false,
    need_create: false,
  })
}

///|
fn Parser::p_impl(self : Parser) -> Decl raise ParseErr {
  match self.attempt(p => p.p_impl_for_form()) {
    Some(d) => return d
    None => ()
  }
  // Inherent impl: `impl T { ... }` gets a synthesized trait name.
  if self.peek() != ImplKeyword {
    self.fail("expect `impl`")
  }
  self.pos = self.pos + 1
  let params = self.p_optional_impl_params()
  let name = self.p_raw()
  let (methods, assoc, statics) = self.p_impl_body()
  let synth = match name {
    Raw::Var(n) => "$inherent$" + n.text
    _ => "$inherent"
  }
  let trait_params : Array[Raw] = []
  let mut i = 0
  while i < params.length() {
    trait_params.push(Raw::Var(params[i].name))
    i = i + 1
  }
  Decl::Impl(ImplDecl::{
    name,
    params,
    trait_name: Spanned::{ span: empty_span(), text: synth, },
    trait_params,
    methods,
    assoc,
    statics,
    from_class: false,
    need_create: true,
  })
}

///|
fn Parser::p_decl_plain(self : Parser) -> Decl raise ParseErr {
  match self.try_expand_decl() {
    Some(d) => return d
    None => ()
  }
  // `#[derive(...)]` is optional: `#[macro_export]` also starts with `#`.
  match self.attempt(p => p.p_derive_attr()) {
    Some(traits) => {
      self.skip_endlines()
      let inner = self.p_decl_plain()
      return Decl::Derive(DeriveDecl::{ traits, decl: inner, })
    }
    None => ()
  }
  match self.attempt(p => p.p_def()) {
    Some(d) => return d
    None => ()
  }
  match self.attempt(p => p.p_print()) {
    Some(d) => return d
    None => ()
  }
  match self.attempt(p => p.p_enum()) {
    Some(d) => return d
    None => ()
  }
  match self.attempt(p => p.p_struct()) {
    Some(d) => return d
    None => ()
  }
  match self.attempt(p => p.p_trait_def()) {
    Some(d) => return d
    None => ()
  }
  match self.attempt(p => p.p_class()) {
    Some(d) => return d
    None => ()
  }
  match self.attempt(p => p.p_impl()) {
    Some(d) => return d
    None => ()
  }
  self.fail("expect declaration")
  Decl::Println(Raw::Hole)
}

///|
fn Parser::p_top(self : Parser) -> Decl? raise ParseErr {
  match self.attempt(p => p.p_macro_def()) {
    Some(_) => None
    None => Some(self.p_decl_plain())
  }
}

///|
/// Parse a whole source file into declarations.
///
/// Comments are stripped (length-preserving) before lexing. Declarations are
/// separated by at least one newline, exactly as upstream requires.
pub fn parse(src : String) -> Array[Decl] raise ParseErr {
  let toks = lex(preprocess(src))
  let p = Parser::new(toks)
  let decls : Array[Decl] = []
  if p.at(Eof) {
    return decls
  }
  match p.p_top() {
    Some(d) => decls.push(d)
    None => ()
  }
  while p.at(EndLine) {
    p.skip_endlines()
    if p.at(Eof) {
      break
    }
    match p.p_top() {
      Some(d) => decls.push(d)
      None => ()
    }
  }
  if !p.at(Eof) {
    let t = p.cur()
    let end = if t.span.end > t.span.start {
      t.span.end
    } else {
      t.span.start + 1
    }
    p.mark_failure()
    raise ParseErr(
      "parse error: leftover token `" +
      t.text +
      "` at " +
      t.span.start.to_string() +
      ".." +
      end.to_string(),
      p.pos,
    )
  }
  decls
}
