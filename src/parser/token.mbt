/// Token kinds and spans for the Typort surface syntax (port of
/// `src/L13a_hybrid/parser/lex.rs`).

///|
/// Half-open range of **character** offsets into the source text.
pub(all) struct Span {
  start : Int32
  end : Int32
}

///|
/// Construct a span.
pub fn Span::new(start : Int32, end : Int32) -> Span {
  { start, end, }
}

///|
/// Length of the span in characters.
pub fn Span::length(self : Span) -> Int32 {
  self.end - self.start
}

///|
/// Token kinds. Mirrors upstream `TokenKind` one-for-one.
#derive(Eq)
pub(all) enum TokenKind {
  DefKeyword
  LetKeyword
  PrintlnKeyword
  EnumKeyword
  StructKeyword
  NewKeyword
  TypeKeyword
  MatchKeyword
  CaseKeyword
  TraitKeyword
  ImplKeyword
  ForKeyword
  ThisKeyword
  MacroKeyword
  ClassKeyword
  // `by` delimits proof steps in a `calc` chain. A keyword (not an
  // identifier) so that `z by rfl` does not parse as application.
  ByKeyword
  // `where` starts a constraint clause after a def's parameters.
  WhereKeyword
  Hole
  LParen
  RParen
  LSquare
  RSquare
  LCurly
  RCurly
  Dot
  Eq
  Semi
  Colon
  Arrow
  DoubleArrow
  Lambda
  Comma
  AssignEq
  Ident
  MacroIdent
  Num
  Op
  Str
  EndLine
  ErrToken
  Eof
}

///|
/// User-facing rendering of a token kind (error messages).
pub fn TokenKind::describe(self : TokenKind) -> String {
  match self {
    DefKeyword => "`def`"
    LetKeyword => "`let`"
    PrintlnKeyword => "`println`"
    EnumKeyword => "`enum`"
    StructKeyword => "`struct`"
    NewKeyword => "`new`"
    TypeKeyword => "`Type`"
    MatchKeyword => "`match`"
    CaseKeyword => "`case`"
    TraitKeyword => "`trait`"
    ImplKeyword => "`impl`"
    ForKeyword => "`for`"
    ThisKeyword => "`this`"
    MacroKeyword => "`macro_rules`"
    ClassKeyword => "`class`"
    ByKeyword => "`by`"
    WhereKeyword => "`where`"
    Hole => "`_`"
    LParen => "`(`"
    RParen => "`)`"
    LSquare => "`[`"
    RSquare => "`]`"
    LCurly => "`{`"
    RCurly => "`}`"
    Dot => "`.`"
    Eq => "`=`"
    Semi => "`;`"
    Colon => "`:`"
    Arrow => "`->`"
    DoubleArrow => "`=>`"
    Lambda => "`\\`"
    Comma => "`,`"
    AssignEq => "`:=`"
    Ident => "identifier"
    MacroIdent => "macro identifier"
    Num => "number"
    Op => "operator"
    Str => "string"
    EndLine => "newline"
    ErrToken => "unexpected token"
    Eof => "end of file"
  }
}

///|
/// A lexed token: kind, source text and span.
pub(all) struct Token {
  kind : TokenKind
  text : String
  span : Span
}

///|
/// Keyword table (order/behaviour mirrors upstream).
pub fn keyword_kind(text : String) -> TokenKind? {
  match text {
    "def" => Some(DefKeyword)
    "let" => Some(LetKeyword)
    "println" => Some(PrintlnKeyword)
    "enum" => Some(EnumKeyword)
    "struct" => Some(StructKeyword)
    "new" => Some(NewKeyword)
    "Type" => Some(TypeKeyword)
    "match" => Some(MatchKeyword)
    "case" => Some(CaseKeyword)
    "trait" => Some(TraitKeyword)
    "impl" => Some(ImplKeyword)
    "for" => Some(ForKeyword)
    "this" => Some(ThisKeyword)
    "macro_rules" => Some(MacroKeyword)
    "where" => Some(WhereKeyword)
    "class" => Some(ClassKeyword)
    "by" => Some(ByKeyword)
    _ => None
  }
}

///|
/// Operator spelling table: punctuation that gets its own token kind.
pub fn operator_kind(text : String) -> TokenKind? {
  match text {
    "_" => Some(Hole)
    "(" => Some(LParen)
    ")" => Some(RParen)
    "[" => Some(LSquare)
    "]" => Some(RSquare)
    "{" => Some(LCurly)
    "}" => Some(RCurly)
    "." => Some(Dot)
    "," => Some(Comma)
    "=" => Some(Eq)
    ";" => Some(Semi)
    ":" => Some(Colon)
    "->" => Some(Arrow)
    "=>" => Some(DoubleArrow)
    "\\" => Some(Lambda)
    ":=" => Some(AssignEq)
    _ => None
  }
}
