///|
/// Lexer and comment preprocessor for the Typort surface syntax.
///
/// Port of `src/L13a_hybrid/parser/lex.rs` plus the `preprocess` comment
/// stripper. One deliberate difference from upstream: spans are **character**
/// offsets, not byte offsets (upstream preserves byte lengths so non-ASCII
/// comment characters expand to `len_utf8` spaces; here every comment
/// character becomes exactly one space).
fn code(c : Char) -> Int32 {
  c.to_int()
}

///|
fn is_ws(c : Char) -> Bool {
  let n = code(c)
  n == 32 || n == 9 || n == 10 || n == 13 || n == 11 || n == 12
}

///|
fn is_space_tab_cr(c : Char) -> Bool {
  let n = code(c)
  n == 32 || n == 9 || n == 13
}

///|
fn is_ascii_alpha(c : Char) -> Bool {
  let n = code(c)
  (n >= 65 && n <= 90) || (n >= 97 && n <= 122)
}

///|
fn is_digit_char(c : Char) -> Bool {
  let n = code(c)
  n >= 48 && n <= 57
}

///|
/// Identifiers start with a letter or underscore (upstream uses Unicode
/// alphabetic; this port is ASCII-only and says so).
fn is_ident_start(c : Char) -> Bool {
  is_ascii_alpha(c) || code(c) == 95
}

///|
fn is_ident_char(c : Char) -> Bool {
  is_ident_start(c) || is_digit_char(c)
}

///|
/// Operator character class, mirroring upstream `op()` exactly.
fn is_op_char(c : Char) -> Bool {
  let n = code(c)
  (n >= 33 && n <= 39) ||
  (n >= 42 && n <= 47) ||
  ((n >= 58 && n <= 64) && n != 59) ||
  n == 92 ||
  ((n >= 94 && n <= 96) && n != 95) ||
  n == 124 ||
  n == 126
}

///|
fn slice_chars(cs : Array[Char], from : Int32, to : Int32) -> String {
  String::from_array(cs[from:to])
}

///|
/// Scan a string literal starting at the opening quote.
fn scan_string(cs : Array[Char], i : Int32) -> (Int32, TokenKind, String)? {
  let n = cs.length()
  if i >= n || cs[i] != '"' {
    return None
  }
  let mut j = i + 1
  while j < n {
    if cs[j] == '"' {
      return Some((j + 1, Str, slice_chars(cs, i + 1, j)))
    }
    if cs[j] == '\\' {
      j = j + 2
    } else {
      j = j + 1
    }
  }
  None
}

///|
/// Scan `$name` (macro metavariable token).
fn scan_macro_ident(cs : Array[Char], i : Int32) -> (Int32, TokenKind, String)? {
  let n = cs.length()
  if i >= n || cs[i] != '$' {
    return None
  }
  if i + 1 >= n || !is_ident_start(cs[i + 1]) {
    return None
  }
  let mut j = i + 2
  while j < n && is_ident_char(cs[j]) {
    j = j + 1
  }
  Some((j, MacroIdent, slice_chars(cs, i, j)))
}

///|
/// Scan a single bracket of any kind.
fn scan_brace(cs : Array[Char], i : Int32) -> (Int32, TokenKind, String)? {
  let n = cs.length()
  if i >= n {
    return None
  }
  let kind = match code(cs[i]) {
    40 => Some(LParen)
    41 => Some(RParen)
    91 => Some(LSquare)
    93 => Some(RSquare)
    123 => Some(LCurly)
    125 => Some(RCurly)
    _ => None
  }
  match kind {
    Some(k) => Some((i + 1, k, slice_chars(cs, i, i + 1)))
    None => None
  }
}

///|
/// Scan an operator run and classify it.
fn scan_op(cs : Array[Char], i : Int32) -> (Int32, TokenKind, String)? {
  let n = cs.length()
  if i >= n || !is_op_char(cs[i]) {
    return None
  }
  let mut j = i
  while j < n && is_op_char(cs[j]) {
    j = j + 1
  }
  let text = slice_chars(cs, i, j)
  let kind = match operator_kind(text) {
    Some(k) => k
    None => Op
  }
  Some((j, kind, text))
}

///|
/// Scan a number (digit run).
fn scan_num(cs : Array[Char], i : Int32) -> (Int32, TokenKind, String)? {
  let n = cs.length()
  if i >= n || !is_digit_char(cs[i]) {
    return None
  }
  let mut j = i
  while j < n && is_digit_char(cs[j]) {
    j = j + 1
  }
  Some((j, Num, slice_chars(cs, i, j)))
}

///|
/// Scan `;`, a lone `_` (hole) or an identifier/keyword.
fn scan_ident(cs : Array[Char], i : Int32) -> (Int32, TokenKind, String)? {
  let n = cs.length()
  if i >= n {
    return None
  }
  if code(cs[i]) == 59 {
    return Some((i + 1, Semi, ";"))
  }
  if code(cs[i]) == 95 && (i + 1 >= n || !is_ident_char(cs[i + 1])) {
    return Some((i + 1, Hole, "_"))
  }
  if !is_ident_start(cs[i]) {
    return None
  }
  // Upstream matches a greedy letter/underscore run then a filename-style
  // alphanumeric tail; a digit therefore ends the head but not the token.
  let mut j = i
  while j < n && is_ident_start(cs[j]) {
    j = j + 1
  }
  while j < n && is_ident_char(cs[j]) {
    j = j + 1
  }
  let text = slice_chars(cs, i, j)
  let kind = match keyword_kind(text) {
    Some(k) => k
    None => Ident
  }
  Some((j, kind, text))
}

///|
/// Try every token alternative in the upstream order.
fn scan_token(cs : Array[Char], i : Int32) -> (Int32, TokenKind, String)? {
  match scan_string(cs, i) {
    Some(t) => Some(t)
    None =>
      match scan_macro_ident(cs, i) {
        Some(t) => Some(t)
        None =>
          match scan_brace(cs, i) {
            Some(t) => Some(t)
            None =>
              match scan_op(cs, i) {
                Some(t) => Some(t)
                None =>
                  match scan_num(cs, i) {
                    Some(t) => Some(t)
                    None => scan_ident(cs, i)
                  }
              }
          }
      }
  }
}

///|
fn skip_space_tab_cr(cs : Array[Char], i : Int32) -> Int32 {
  let n = cs.length()
  let mut j = i
  while j < n && is_space_tab_cr(cs[j]) {
    j = j + 1
  }
  j
}

///|
/// Lex source text into tokens.
///
/// Whitespace is skipped; a run of newlines becomes a single `EndLine`
/// token; the first unrecognised character starts one `ErrToken`. Lexing
/// stops when nothing can be consumed (the upstream lexer behaves the same
/// way for exotic whitespace).
pub fn lex(src : String) -> Array[Token] {
  let cs = src.to_array()
  let n = cs.length()
  let out : Array[Token] = []
  let mut i = 0
  while i < n && is_ws(cs[i]) {
    i = i + 1
  }
  while i < n {
    match scan_token(cs, i) {
      Some((end, kind, text)) => {
        out.push(Token::{ kind, text, span: Span::new(i, end), })
        i = skip_space_tab_cr(cs, end)
      }
      None =>
        if code(cs[i]) == 10 {
          let mut j = i
          while j < n && code(cs[j]) == 10 {
            j = j + 1
          }
          out.push(Token::{ kind: EndLine, text: "\n", span: Span::new(i, j), })
          i = skip_space_tab_cr(cs, j)
        } else {
          let mut j = i
          while j < n && !is_ws(cs[j]) {
            j = j + 1
          }
          if j == i {
            break
          }
          out.push(Token::{
            kind: ErrToken,
            text: slice_chars(cs, i, j),
            span: Span::new(i, j),
          })
          i = skip_space_tab_cr(cs, j)
        }
    }
  }
  out
}

///|
/// Strip `//` and `/* */` comments, leaving string literals untouched.
///
/// Comment characters are replaced by spaces (one space per character), and
/// the newline ending a line comment is preserved, so token offsets stay put.
pub fn preprocess(src : String) -> String {
  let cs = src.to_array()
  let n = cs.length()
  let sb = StringBuilder()
  let mut i = 0
  let mut in_string = false
  let mut escaped = false
  while i < n {
    let c = cs[i]
    if in_string {
      sb.write_char(c)
      if escaped {
        escaped = false
      } else if code(c) == 92 {
        escaped = true
      } else if code(c) == 34 {
        in_string = false
      }
      i = i + 1
      continue
    }
    if code(c) == 34 {
      in_string = true
      sb.write_char(c)
      i = i + 1
      continue
    }
    if code(c) == 47 && i + 1 < n && code(cs[i + 1]) == 47 {
      sb.write_char(' ')
      sb.write_char(' ')
      i = i + 2
      while i < n && code(cs[i]) != 10 {
        sb.write_char(' ')
        i = i + 1
      }
      continue
    }
    if code(c) == 47 && i + 1 < n && code(cs[i + 1]) == 42 {
      sb.write_char(' ')
      sb.write_char(' ')
      i = i + 2
      while i < n {
        if code(cs[i]) == 42 && i + 1 < n && code(cs[i + 1]) == 47 {
          sb.write_char(' ')
          sb.write_char(' ')
          i = i + 2
          break
        }
        sb.write_char(' ')
        i = i + 1
      }
      continue
    }
    sb.write_char(c)
    i = i + 1
  }
  sb.to_string()
}
