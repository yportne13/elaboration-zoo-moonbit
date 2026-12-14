/// Core representation of the normalized-by-evaluation engine.
///
/// Port of the value layer in upstream `src/L13a_hybrid/mod.rs` (`Tm`, `Val`,
/// `Env`, `Spine`, `Closure`, `Lvl`, `Ix`). One deliberate difference: this
/// stage carries plain `String` names instead of `Span<SmolStr>`, and free
/// globals do not panic — an unbound name stays a neutral `Decl`.

///|
/// Explicit or implicit position of an argument.
#derive(Eq)
pub(all) enum Icit {
  Impl
  Expl
}

///|
/// De Bruijn index (0 = most recently bound variable).
pub(all) struct Ix {
  index : Int32
}

///|
/// De Bruijn level (0 = outermost binder ever introduced).
pub(all) struct Lvl {
  level : Int32
}

///|
/// Semantic environment: newest binding first.
pub(all) enum Env {
  ENil
  ECons(Val, Env)
}

///|
/// Argument spine: head is the **last** applied argument.
pub(all) enum Spine {
  SNil
  SCons(Val, Icit, Spine)
}

///|
/// A closure: body plus the environment it was created in.
pub(all) struct Closure {
  env : Env
  body : Tm
}

///|
/// Core terms (checked syntax).
pub(all) enum Tm {
  /// De Bruijn index.
  Var(Ix)
  /// Global reference (definition / enum / constructor).
  Decl(String)
  /// Projection `recv.field`.
  Obj(Tm, String)
  Lam(String, Icit, Tm)
  App(Tm, Tm, Icit)
  /// Universe `Type n`.
  U(Int32)
  Pi(String, Icit, Tm, Tm)
  /// `let x : ty = val in body`.
  Let(String, Tm, Tm, Tm)
  LiteralType
  LiteralIntro(String)
  Prim(String)
}

///|
/// Semantic values.
pub(all) enum Val {
  /// Neutral variable at a level.
  Rigid(Lvl, Spine)
  /// Unexpanded (or stuck) global.
  Decl(String, Spine)
  Obj(Val, String, Spine)
  Lam(String, Icit, Closure)
  Pi(String, Icit, Val, Closure)
  U(Int32)
  LiteralType
  LiteralIntro(String)
  Prim(String, Spine)
}

///|
/// Prepend one argument to a spine.
pub fn Spine::prepend(self : Spine, v : Val, icit : Icit) -> Spine {
  SCons(v, icit, self)
}

///|
/// Prepend one environment entry.
pub fn Env::prepend(self : Env, v : Val) -> Env {
  ECons(v, self)
}

///|
/// Look up the `i`-th environment entry (0 = most recent).
pub fn Env::nth(self : Env, i : Int32) -> Val? {
  let mut env = self
  let mut k = i
  while k > 0 {
    match env {
      ECons(_, rest) => env = rest
      ENil => return None
    }
    k = k - 1
  }
  match env {
    ECons(v, _) => Some(v)
    ENil => None
  }
}

///|
/// Number of bindings in the environment.
pub fn Env::length(self : Env) -> Int32 {
  let mut env = self
  let mut n = 0
  while true {
    match env {
      ECons(_, rest) => {
        n = n + 1
        env = rest
      }
      ENil => break
    }
  }
  n
}

///|
/// A fresh rigid variable at a level.
pub fn rigid(l : Lvl) -> Val {
  Rigid(l, SNil)
}

///|
/// Level to index conversion at a cut depth.
///
/// A rigid variable at level `x` read back in a context of `l` binders is
/// `l - x - 1` binders away. Out-of-range `x` (only reachable on display
/// paths) degrades to index 0, matching upstream.
pub fn lvl2ix(l : Lvl, x : Lvl) -> Ix {
  if x.level >= l.level {
    Ix::{ index: 0, }
  } else {
    Ix::{ index: l.level - x.level - 1, }
  }
}
