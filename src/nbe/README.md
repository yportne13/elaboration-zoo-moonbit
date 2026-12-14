# src/nbe — normalization by evaluation

Port of the value layer in upstream `src/L13a_hybrid/mod.rs`.

## What is ported

| Piece | Notes |
| --- | --- |
| `types.mbt` | `Ix` (de Bruijn index), `Lvl` (level), `Tm` (core terms), `Val` (semantic values), `Env` / `Spine` (cons lists like upstream's `List`), `Closure`, `Icit`, `lvl2ix` |
| `nbe.mbt` | `Compiler` with a declaration table, `eval`, `v_app` / `v_app_sp`, `closure_apply`, `force` (unfolds globals and stuck projections, retries stuck matches once the scrutinee becomes a constructor, with the self-reference guard for recursive definitions), `quote` / `quote_sp`, `normalize`, and the compiled matcher `eval_aux` / `eval_arm` |
| `pretty.mbt` | de Bruijn indices resolved against the binder stack (this port's `rename`) |

## Deliberate differences

- **No panics.** Upstream aborts on an unbound de Bruijn index, an unbound global
  and an impossible application. Here the first two become `NbeError` (or a
  stuck neutral for free globals) and the third raises, so a library user gets an
  error instead of a dead process.
- **Names are `String`**, not `Span<SmolStr>`. Spans return when error
  reporting needs source locations.
- **Globals are an association list**, not a hash map — deterministic order and
  no extra dependency at this scale.

## Known limitation (with undo condition)

Reading back a **stuck** match emits its arm bodies as-is. Upstream re-evaluates
them under fresh rigids so that `quote`/`eval` round-trip exactly; an arm body
that references the match binders therefore reads back with out-of-scope de
Bruijn indices here. Undo when the fresh-rigid readback from upstream `mod.rs`
(`Val::Match` arm of `quote_arm`) is ported — no test pins this behaviour,
only this note.

## Not ported yet (next stages)

- metavariables (`Flex`) with the metacontext and the fuel budget
- pattern refinement (`VSub` / `frcs`)
- primitives (`Prim` reduction)

## Tests

`moon test` — 13 tests: beta reduction, church numerals, `let`, global
unfolding, pi quoting, neutral application, the recursive-definition guard,
unbound indexes, constructor values, field projection, wildcard and
constructor-pattern match reduction, and a stuck match on a neutral scrutinee.