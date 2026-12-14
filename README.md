# elaboration-zoo-moonbit

[![CI](https://github.com/yportne13/elaboration-zoo-moonbit/actions/workflows/ci.yml/badge.svg)](https://github.com/yportne13/elaboration-zoo-moonbit/actions/workflows/ci.yml)

A [MoonBit](https://www.moonbitlang.com/) rewrite of the **L13a** compiler layer of
[elaboration-zoo-lsp](https://github.com/yportne13/elaboration-zoo-lsp) — *Typort*, a
dependently typed language in the Martin-Löf tradition, elaborated with normalization by
evaluation, and carrying a SpinalHDL-flavoured hardware surface.

> **Status: parser complete.** The lexer, the AST, the full declaration grammar
> (`def` / `enum` / `struct` / `trait` / `class` / `impl` / `#[derive]`) and
> `macro_rules` with matcher/transcriber/expansion live in
> [`src/parser`](src/parser/README.md), with 59 tests pinned to upstream behaviour (including the real `calc` prelude).
> No surface construct is rejected as unimplemented.

## What L13a is

Upstream keeps thirteen *chapters*, each one a complete, standalone compiler: chapter *N*
is chapter *N-1* plus one new mechanism, so every layer can be read, built and tested on
its own. **L13a** is the *hybrid* layer — the full compiler core, not a fragment of one:

| Area | Contents |
| --- | --- |
| Parsing | hand-written parser: operator-precedence table, call and argument forms, tuple literals and tuple / destructuring `let`, `by`-guided proof blocks, `class` + `#[derive]`, and Verilog-compatible atoms — `{a, b}` concatenation, `8'h2A` sized literals, reduction operators `&a` / `\|a` / `^a` |
| Elaboration | bidirectional checking; metavariables (holes) with pattern unification; implicit-argument inference; pruning and occurs check; dependent `enum` / `struct` (GADT-style indexed families) with coverage checking; cumulative `Type N` universes; `trait`/`impl` typeclasses with a Prolog-shaped, Val-level solver; `macro_rules` macros; qualified `Type.method` inherent dispatch |
| Evaluation | normalization by evaluation: force / quote / rename / substitution over a value layer shared with the elaborator |
| Support | core prelude loader, LSP observation tables (`surface.rs`, `observe.rs`), a structural fast path for equality, and a bump-allocated *twin* implementation used as an independent differential-testing oracle |

## Why MoonBit

The upstream core is Rust, and NbE is graph-shaped: values are shared, self-referential
and mutated through internal mutability, and the elaborator keeps several mutually
recursive tables alive at once. That is the shape a borrow checker handles worst, which
is why upstream leans on `Rc<Val>` everywhere. The hope here is that a garbage-collected
host makes the same value layer cheaper to write and cheaper to read without changing a
single semantic rule.

Two secondary motivations:

- **compile speed** — `moon check` over an incremental workspace, for a project upstream
  builds as thirteen parallel compilers;
- **distribution** — first-class WASM, a package manager, and a toolchain that can ship
  the LSP server and a browser playground from the same sources.

## Roadmap

- [x] CI: `moon fmt` + `moon check --deny-warn` + `moon test` on Linux and Windows
- [x] Lexer, AST, expression/pattern grammar and declarations ([`src/parser`](src/parser/README.md))
- [x] `macro_rules`: matcher, transcriber and expansion
- [x] Value layer core: `Tm`/`Val`/`Env`/`Closure` + eval / force / quote ([`src/nbe`](src/nbe/README.md))
- [x] Value layer extension: `Sum`/`SumCase`/`Match` projection and compiled-pattern matching
- [ ] Value layer extension: metavariables, pattern refinement, primitives
- [ ] Elaboration: bidirectional checking `Raw → Tm`
- [ ] Bidirectional elaboration: metas, pattern unification, implicits, pruning
- [ ] Dependent pattern matching and coverage checking
- [ ] `trait`/`impl` typeclass solving, `macro_rules`, qualified dispatch
- [ ] Prelude loader and CLI
- [ ] Differential testing: same input programs as the Rust implementation, same verdicts

## Repository layout

```
moon.mod
cmd/main/         # CLI entry point (placeholder)
src/parser/       # lexer, AST, grammar (partial — see src/parser/README.md)
```

Planned package split: `src/l13a/` for the core (parser, elaboration, unification, values)
and `src/prelude/` for the prelude loader; both get added as the port proceeds.

## Building

Requires the MoonBit CLI: <https://www.moonbitlang.com/download/>.

```bash
moon check
moon test
moon run cmd/main
```

Verified with `moon 0.1.20261207` on Windows and in CI on Linux.

## Licence

Apache-2.0 — see [LICENSE](LICENSE).

---

## 中文提要

本仓是 **Typort**（[elaboration-zoo-lsp](https://github.com/yportne13/elaboration-zoo-lsp)）
**L13a 层**的 MoonBit 重写。上游是一门依赖类型语言（Martin-Löf 类型论）的完整编译器：
NbE 风格的 elaboration、依赖模式匹配与覆盖检查、typeclass、`macro_rules`、`Type N` 宇宙，
外加一套 SpinalHDL 风格的 HDL 语法面。L13a 是其中的「完整编译器核心」这一章，不是片段。

当前仓库只有脚手架：构建元数据、目录、许可证，代码尚未开始。重写的目标是**行为对齐**
（同一批输入程序给出同一个 verdict），而不是照搬 Rust 的表示层。选 MoonBit 作宿主，是为了
拿它与 Rust 逐项对照：同一套依赖类型编译器的值层，在 GC + 值/引用语义下是否更省事；
增量构建与 WASM 目标，是否更利于把 LSP 服务器与浏览器 playground 发出去。

路线图、目录规划与构建指令见上方英文部分。