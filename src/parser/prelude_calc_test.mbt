///|
/// Verbatim copy of upstream `src/prelude/core/calc.typort` (the
/// macro-heavy `calc` chain), used as a real-world parser regression.
let calc_prelude = "// ============================================================\n// calc — Lean4 `calc` / Agda `reasoning` style equality chains\n//\n//   def foo: Eq a d =\n//       calc {\n//           a = b by p1\n//           b = c by p2\n//           c = d by p3\n//       }\n//\n// Each step is `<term> = <term> by <proof>`; steps are newline-separated\n// (the macro system cannot match `;`). A single-line chain\n// `calc a = b by p1 = c by p2` is also accepted.\n//\n// Expansion is a let chain instead of nested `trans` (repetition\n// transcription is flat, so nested parentheses cannot be generated):\n//   let _c : Eq (a) (b) = (p1);\n//   let _ : Eq (b) (c) = (p2);     -- per-step check of the WRITTEN terms\n//   let _c = trans (_c) (p2);\n//   let _ : Eq (c) (d) = (p3);\n//   let _c = trans (_c) (p3);\n//   _c\n// The first step's annotated let checks both written ends against the\n// proof; every later step gets an annotated check-let that verifies the\n// written `$x2 = $z` against the proof `$q` (BOTH ends written out — the\n// earlier hole-annotated `Eq _ _ ($z)` left unsolved metas `?x n n`, see\n// docs/calc-reasoning-design.md §9.2.1/§9.6), then the trans let composes\n// the running chain and forces step continuity (previous right end == next\n// left end). The final `_c : Eq a d` is checked against the enclosing\n// annotation.\n//\n// Design notes: see docs/calc-reasoning-design.md. The `by` keyword is a\n// dedicated token (TokenKind::ByKeyword): it is not an Op and not an Ident,\n// so the expression parser never consumes it, and the `$y: raw` fragment\n// stops cleanly right before it. This is what makes the\n// `a = b by p1` shape parseable — a Lean-style `:=` would be lexed as an\n// infix Op and swallowed by the raw fragment (see docs §4.2).\n// ============================================================\n\n#[macro_export]\nmacro_rules calc {\n    // Braced multi-line form: calc { a = b by p1 ... } (steps newline-separated)\n    // Each repetition unit starts with the next step's LEFT term, so a\n    // newline (skipped by the repetition separator) is followed by an ident\n    // and matches; a unit starting with `=` would fail after any newline.\n    // The matcher opens with `{` (not `( {`) because the call site is\n    // `calc {` — a leading LParen would never match.\n    ( { $( $x: raw = $y: raw by $p: raw $( $x2: raw = $z: raw by $q: raw )* )+ } ) => {\n        let _c : Eq ($x) ($y) = ($p);\n        $( let _ : Eq ($x2) ($z) = ($q);\n           let _c = trans (_c) ($q); )*\n        _c\n    };\n    // Single-line form: calc a = b by p1 = c = d by p2\n    // (steps chained by `=` — after a step's proof comes `=` then the next\n    // step's LEFT term, so the repetition unit must LEAD with `=`; a unit\n    // starting with `$x2` would fail on the chain's `=` separator, matching\n    // only the first step and dropping the rest)\n    ($x: raw = $y: raw by $p: raw $( = $x2: raw = $z: raw by $q: raw )*) => {\n        let _c : Eq ($x) ($y) = ($p);\n        $( let _ : Eq ($x2) ($z) = ($q);\n           let _c = trans (_c) ($q); )*\n        _c\n    };\n}\n\n"

///|
test "the calc prelude parses with no declarations" {
  let ds = try! @parser.parse(calc_prelude)
  inspect(ds.length(), content="0")
}

///|
test "calc expands a braced chain into a let chain" {
  let program = calc_prelude +
    "\ndef demo: Eq a c = calc {\n  a = b by p1\n  b = c by p2\n}"
  let ds = try! @parser.parse(program)
  inspect(ds.length(), content="1")
  inspect(
    ds[0].pretty(),
    content=(
      #|def demo() : ((Eq a) c) = let _c : ((Eq a) b) = p1 in let _ : ((Eq b) c) = p2 in let _c = ((trans _c) p2) in _c
    ),
  )
}
