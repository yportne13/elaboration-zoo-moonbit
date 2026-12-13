# src/parser — surface syntax

MoonBit port of the upstream `src/L13a_hybrid/parser/` (lexer + AST + grammar).

## What is ported

| Module | Contents |
| --- | --- |
| `token.mbt` | `TokenKind` (one-for-one with upstream), keyword and operator tables, spans |
| `lexer.mbt` | `preprocess` comment stripper and the lexer: operator runs (`->`, `=>`, `:=`, `\\`), string literals with escapes, macro metavariables (`$x`), holes vs `_1` identifiers, digit runs, `EndLine` tokens, Verilog atoms (`8'h2A`, `{a, b}`, `&a`) |
| `ast.mbt` | `Icit` / `Either` / `Span` / `Pattern` / `Raw` / `Decl`, mirroring upstream `syntax.rs` |
| `parser.mbt` | recursive descent with backtracking: atoms, application spines (`f a`, `f(a, b)`, `f[A, x = b]`), the upstream binding-power table for prefix/infix operators and `?` mux, λ and Π binders, `let` (including tuple destructuring), `match` arms, struct/constructor patterns, `new`, `where` desugaring to implicit parameters, and `def` / `enum` / `struct` / `println` / `#[derive(...)]` declarations |
| `pretty.mbt` | compact S-expression rendering used by diagnostics and tests |

## Deliberate differences from upstream

- **Spans are character offsets**, not byte offsets. Upstream replaces comment
  characters with `len_utf8` spaces to keep *byte* offsets stable; this port
  replaces one comment character with one space to keep *character* offsets
  stable. The LSP layer will need a conversion.
- **Identifiers are ASCII**: upstream uses Unicode `is_alphabetic`; no real
  program in the corpus depends on it.

## Not ported yet — these fail loudly

`trait`, `class` and `impl` declarations and `macro_rules` (definition,
matcher, transcriber and expansion) raise `ParseErr` with an explicit
"not ported yet" message. They are the next milestone; nothing is silently
dropped (a program using them is rejected, not half-parsed).

## Tests

`moon test` — 38 tests covering lexing, preprocessing and parsing; each
expected AST is reviewed against upstream behaviour, not regenerated blindly.
