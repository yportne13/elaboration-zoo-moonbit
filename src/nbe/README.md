# src/nbe — normalization by evaluation

Port of the value layer in upstream `src/L13a_hybrid/mod.rs`.

## What is ported

| Piece | Notes |
| --- | --- |
| `types.mbt` | `Ix` (de Bruijn index), `Lvl` (level), `Tm` (core terms), `Val` (semantic values), `Env` / `Spine` (cons lists like upstream's `List`), `Closure`, `Icit`, `lvl2ix` |
| `nbe.mbt` | `Compiler` with a declaration table, `eval`, `v_app` / `v_app_sp`, `closure_apply`, `force` (unfolds globals and stuck projections, with the self-reference guard for recursive definitions), `quote` / `quote_sp`, `normalize` |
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

## Not ported yet (next stages)

- `Sum` / `SumCase` / `Match` values and projection (`project` is currently a
  stub returning `None`, so every `.field` stays stuck)
- metavariables (`Flex`) with the metacontext and the fuel budget
- pattern refinement (`VSub` / `frcs`)
- primitives (`Prim` reduction)

## Tests

`moon test` — 8 tests: beta reduction, church numerals, `let`, global unfolding,
pi quoting, neutral application, the recursive-definition guard, and unbound
indexes reporting an error.
