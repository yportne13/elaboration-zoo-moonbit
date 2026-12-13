# src/parser — surface syntax

MoonBit port of the upstream `src/L13a_hybrid/parser/` (lexer + AST + grammar).

## What is ported

| Module | Contents |
| --- | --- |
| `token.mbt` | `TokenKind` (one-for-one with upstream), keyword and operator tables, spans |
| `lexer.mbt` | `preprocess` comment stripper and the lexer: operator runs (`->`, `=>`, `:=`, `\\`), string literals with escapes, macro metavariables (`$x`), holes vs `_1` identifiers, digit runs, `EndLine` tokens, Verilog atoms (`8'h2A`, `{a, b}`, `&a`) |
| `ast.mbt` | `Icit` / `Either` / `Span` / `Pattern` / `Raw` / `Decl`, mirroring upstream `syntax.rs` |
| `parser.mbt` | recursive descent with backtracking: atoms, application spines (`f a`, `f(a, b)`, `f[A, x = b]`), the upstream binding-power table for prefix/infix operators and `?` mux, λ and Π binders, `let` (including tuple destructuring), `match` arms, struct/constructor patterns, `new`, `where` desugaring to implicit parameters, `def` / `enum` / `struct` / `println` / `#[derive(...)]`, plus `trait` (supertraits, associated types desugared to `outParam` parameters, default bodies), `class` (fields / methods / statements, `impl` header) and `impl` (for-form and inherent form with its synthesized `$inherent` trait) |
| `macro.mbt` | `macro_rules`: matcher tree (`$x:ident/raw/params`, literal tokens, `$(...)* + ?` groups), transcriber splicing with capture substitution and repetition fan-out, the built-in `stringify`, and expansion hooks in `p_raw` / `p_decl` with a 64-level depth budget |
| `pretty.mbt` | compact S-expression rendering used by diagnostics and tests |

## Deliberate differences from upstream

- **Spans are character offsets**, not byte offsets. Upstream replaces comment
  characters with `len_utf8` spaces to keep *byte* offsets stable; this port
  replaces one comment character with one space to keep *character* offsets
  stable. The LSP layer will need a conversion.
- **Identifiers are ASCII**: upstream uses Unicode `is_alphabetic`; no real
  program in the corpus depends on it.

## Macro invocation semantics

A macro call is `name` followed by whatever its matcher expects; the call
site does not get extra parentheses. `twice x` expands, `twice(x)` does not
(the matcher sees `(` and fails, so the call falls back to ordinary
application — same as upstream). A macro whose expansion starts with its own
name recurses until the depth budget (64) stops it with an explicit error.

Nested `$f:Name` fragments invoke another macro from inside a matcher; the
expansion record used by the LSP (`MacroExpansionInfo`) is not ported, since
this package only produces the AST.

## Not ported yet

Nothing in the surface grammar is rejected as unimplemented any more. The LSP
expansion records and cross-file macro tables (`#[macro_export]` export
lists, `parser_with_macros`) are not ported: `parse` handles one file at a
time.

## Tests

`moon test` — 59 tests covering lexing, preprocessing, parsing and macro
expansion; each expected AST is reviewed against upstream behaviour, not
regenerated blindly. `prelude_calc_test.mbt` embeds the verbatim upstream
`src/prelude/core/calc.typort` and checks that it parses and that a two-step
`calc` chain expands into the same let chain the upstream design doc
specifies.