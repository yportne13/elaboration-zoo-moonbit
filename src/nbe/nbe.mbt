/// Normalization by evaluation: evaluation, forcing and readback.
///
/// Port of upstream `src/L13a_hybrid/mod.rs`: `eval`, `v_app`, `v_app_sp`,
/// `closure_apply`, `force`, `quote`, `quote_sp`. Two deliberate
/// differences: operations report errors instead of panicking, and a free
/// global evaluates to a stuck `Decl` rather than aborting.

///|
/// Errors raised by the NbE engine.
pub(all) suberror NbeError {
  NbeError(String)
}

///|
/// Global declaration table plus the NbE operations.
pub(all) struct Compiler {
  /// Association list of `name -> value` (upstream keeps a map; programs here
  /// are small and an ordered list also keeps registration deterministic).
  mut decls : Array[(String, Val)]
}

///|
/// Create an empty compiler.
pub fn Compiler::new() -> Compiler {
  { decls: [], }
}

///|
/// Register (or replace) a global definition.
pub fn Compiler::add_decl(self : Compiler, name : String, value : Val) -> Unit {
  let mut i = 0
  while i < self.decls.length() {
    if self.decls[i].0 == name {
      self.decls[i] = (name, value)
      return
    }
    i = i + 1
  }
  self.decls.push((name, value))
}

///|
/// Evaluate a closed term to a value.
pub fn Compiler::add_and_eval(
  self : Compiler,
  name : String,
  tm : Tm,
) -> Unit raise NbeError {
  let v = self.eval(ENil, tm)
  self.add_decl(name, v)
}

///|
fn Compiler::lookup(self : Compiler, name : String) -> Val? {
  let mut i = 0
  while i < self.decls.length() {
    if self.decls[i].0 == name {
      return Some(self.decls[i].1)
    }
    i = i + 1
  }
  None
}

///|
/// Apply a closure to one argument.
fn Compiler::closure_apply(
  self : Compiler,
  clos : Closure,
  u : Val,
) -> Val raise NbeError {
  self.eval(clos.env.prepend(u), clos.body)
}

///|
/// Apply one argument to a value.
fn Compiler::v_app(
  self : Compiler,
  t : Val,
  u : Val,
  icit : Icit,
) -> Val raise NbeError {
  match t {
    Lam(_, _, clos) => self.closure_apply(clos, u)
    Rigid(x, sp) => Rigid(x, sp.prepend(u, icit))
    Decl(n, sp) => Decl(n, sp.prepend(u, icit))
    Obj(v, n, sp) => Obj(v, n, sp.prepend(u, icit))
    Prim(n, sp) => Prim(n, sp.prepend(u, icit))
    Match(scrut, env, arms, pending) => {
      pending.push((u, icit))
      Match(scrut, env, arms, pending)
    }
    _ => raise NbeError("impossible apply: " + val_tag(t))
  }
}

///|
fn val_tag(v : Val) -> String {
  match v {
    Rigid(_, _) => "a rigid variable"
    Decl(_, _) => "a global"
    Obj(_, _, _) => "a projection"
    Lam(_, _, _) => "a lambda"
    Pi(_, _, _, _) => "a pi type"
    U(_) => "a universe"
    LiteralType => "the literal type"
    LiteralIntro(_) => "a literal"
    Prim(_, _) => "a primitive"
    Sum(_, _, _) => "a sum type"
    SumCase(_, _, _) => "a constructor"
    Match(_, _, _, _) => "a match"
  }
}

///|
/// Apply a spine (head = last applied) to a value.
fn Compiler::v_app_sp(
  self : Compiler,
  t : Val,
  sp : Spine,
) -> Val raise NbeError {
  match sp {
    SNil => t
    SCons(u, icit, rest) => self.v_app(self.v_app_sp(t, rest), u, icit)
  }
}

///|
/// Is the stored definition the self-referential placeholder `Decl(name, [])`?
fn is_self_placeholder(v : Val, name : String) -> Bool {
  match v {
    Decl(n, SNil) => n == name
    _ => false
  }
}

///|
/// Project a field out of a constructor value.
///
/// Returns `None` for now: `Sum` / `SumCase` projection is the next stage of
/// the port, so every projection stays stuck (which is what upstream does for
/// non-constructor receivers).
fn project(v : Val, name : String) -> Val? {
  match v {
    Sum(_, params, _) => param_lookup(params, name)
    // A constructor first exposes its type's index parameters, then its fields.
    SumCase(typ, _, datas) => {
      let from_typ = match typ {
        Sum(_, params, _) => param_lookup(params, name)
        _ => None
      }
      match from_typ {
        Some(v) => Some(v)
        None => {
          let mut i = 0
          while i < datas.length() {
            if datas[i].name == name {
              return Some(datas[i].value)
            }
            i = i + 1
          }
          None
        }
      }
    }
    _ => None
  }
}

///|
fn param_lookup(params : Array[SumParamVal], name : String) -> Val? {
  let mut i = 0
  while i < params.length() {
    if params[i].name == name {
      return Some(params[i].value)
    }
    i = i + 1
  }
  None
}

///|
/// Unfold globals and stuck projections until the value stops changing.
pub fn Compiler::force(self : Compiler, v : Val) -> Val raise NbeError {
  match v {
    Decl(name, sp) =>
      match self.lookup(name) {
        Some(stored) =>
          if is_self_placeholder(stored, name) {
            Decl(name, sp)
          } else {
            self.force(self.v_app_sp(stored, sp))
          }
        None => Decl(name, sp)
      }
    Obj(head, name, sp) => {
      let h = self.force(head)
      match project(h, name) {
        Some(p) => self.force(self.v_app_sp(p, sp))
        None => Obj(h, name, sp)
      }
    }
    Match(scrut, env, arms, pending) => {
      let s = self.force(scrut)
      // Only a constructor value triggers branch selection; a neutral
      // scrutinee keeps the match stuck (upstream `force` does the same).
      match s {
        SumCase(_, _, _) =>
          match self.eval_aux(s, env, arms) {
            Some(res) => {
              let mut v = self.eval(res.env, res.body)
              let mut i = 0
              while i < pending.length() {
                v = self.v_app(v, pending[i].0, pending[i].1)
                i = i + 1
              }
              self.force(v)
            }
            None => Match(s, env, arms, pending)
          }
        _ => Match(s, env, arms, pending)
      }
    }
    other => other
  }
}

///|
/// Evaluate a core term in an environment.
pub fn Compiler::eval(
  self : Compiler,
  env : Env,
  tm : Tm,
) -> Val raise NbeError {
  match tm {
    Var(ix) =>
      match env.nth(ix.index) {
        Some(v) => v
        None =>
          raise NbeError("unbound de Bruijn index " + ix.index.to_string())
      }
    Decl(name) =>
      match self.lookup(name) {
        Some(v) => v
        None => Decl(name, SNil)
      }
    Obj(t, name) => {
      let v = self.eval(env, t)
      match project(v, name) {
        Some(p) => p
        None => Obj(v, name, SNil)
      }
    }
    App(t, u, icit) => {
      let uv = self.eval(env, u)
      self.v_app(self.eval(env, t), uv, icit)
    }
    Lam(name, icit, body) => Lam(name, icit, Closure::{ env, body, })
    Pi(name, icit, a, b) =>
      Pi(name, icit, self.eval(env, a), Closure::{ env, body: b, })
    Let(_, _, t, u) => {
      let tv = self.eval(env, t)
      self.eval(env.prepend(tv), u)
    }
    U(n) => U(n)
    LiteralType => LiteralType
    LiteralIntro(s) => LiteralIntro(s)
    Prim(name) => Prim(name, SNil)
    Sum(name, params, cases) => {
      let vals : Array[SumParamVal] = []
      let mut i = 0
      while i < params.length() {
        vals.push(SumParamVal::{
          name: params[i].name,
          value: self.eval(env, params[i].value),
          ty: self.eval(env, params[i].ty),
          icit: params[i].icit,
        })
        i = i + 1
      }
      Sum(name, vals, cases)
    }
    SumCase(sc) => {
      let datas : Array[SumDataVal] = []
      let mut i = 0
      while i < sc.datas.length() {
        datas.push(SumDataVal::{
          name: sc.datas[i].name,
          value: self.eval(env, sc.datas[i].value),
          icit: sc.datas[i].icit,
        })
        i = i + 1
      }
      SumCase(self.eval(env, sc.typ), sc.case_name, datas)
    }
    Match(scrut, arms) => {
      let s = self.force(self.eval(env, scrut))
      // Branch selection needs a constructor value; anything neutral stays a
      // stuck match so that later forcing can still select a branch.
      match s {
        SumCase(_, _, _) =>
          match self.eval_aux(s, env, arms) {
            Some(res) => self.eval(res.env, res.body)
            None => Match(s, env, arms, [])
          }
        _ => Match(s, env, arms, [])
      }
    }
  }
}

///|
/// Read a value back into syntax at a cut level.
pub fn Compiler::quote(self : Compiler, l : Lvl, v : Val) -> Tm raise NbeError {
  let v = self.force(v)
  match v {
    Rigid(x, sp) => self.quote_sp(l, Var(lvl2ix(l, x)), sp)
    Decl(name, sp) => self.quote_sp(l, Decl(name), sp)
    Obj(head, name, sp) => self.quote_sp(l, Obj(self.quote(l, head), name), sp)
    Lam(name, icit, clos) =>
      Lam(
        name,
        icit,
        self.quote(
          Lvl::{ level: l.level + 1, },
          self.closure_apply(clos, rigid(l)),
        ),
      )
    Pi(name, icit, a, clos) =>
      Pi(
        name,
        icit,
        self.quote(l, a),
        self.quote(
          Lvl::{ level: l.level + 1, },
          self.closure_apply(clos, rigid(l)),
        ),
      )
    U(n) => U(n)
    LiteralType => LiteralType
    LiteralIntro(s) => LiteralIntro(s)
    Prim(name, sp) => self.quote_sp(l, Prim(name), sp)
    Sum(name, params, cases) => {
      let ps : Array[SumParam] = []
      let mut i = 0
      while i < params.length() {
        ps.push(SumParam::{
          name: params[i].name,
          value: self.quote(l, params[i].value),
          ty: self.quote(l, params[i].ty),
          icit: params[i].icit,
        })
        i = i + 1
      }
      Sum(name, ps, cases)
    }
    SumCase(typ, case_name, datas) => {
      let ds : Array[SumData] = []
      let mut i = 0
      while i < datas.length() {
        ds.push(SumData::{
          name: datas[i].name,
          value: self.quote(l, datas[i].value),
          icit: datas[i].icit,
        })
        i = i + 1
      }
      SumCase(SumCaseTm::{ typ: self.quote(l, typ), case_name, datas: ds, })
    }
    // A stuck match only exists while its scrutinee is neutral; the arm bodies
    // are already terms closed over the captured environment, so they are
    // emitted as-is. (Upstream re-evaluates them under fresh rigids to make
    // readback round-trip exactly; that refinement is not ported yet.)
    Match(scrut, _, arms, _) => Match(self.quote(l, scrut), arms)
  }
}

///|
/// Read back a value whose head is stuck on a spine.
fn Compiler::quote_sp(
  self : Compiler,
  l : Lvl,
  tm : Tm,
  sp : Spine,
) -> Tm raise NbeError {
  match sp {
    SNil => tm
    SCons(u, icit, rest) =>
      App(self.quote_sp(l, tm, rest), self.quote(l, u), icit)
  }
}

///|
/// Evaluate a closed term and read it back (normal form).
pub fn Compiler::normalize(self : Compiler, tm : Tm) -> Tm raise NbeError {
  self.quote(Lvl::{ level: 0, }, self.eval(ENil, tm))
}

///|
/// First-matching arm: returns the branch body plus the extended environment.
fn Compiler::eval_aux(
  self : Compiler,
  head : Val,
  env : Env,
  arms : Array[MatchArm],
) -> MatchResult? raise NbeError {
  let h = self.force(head)
  let mut i = 0
  while i < arms.length() {
    match self.eval_arm(h, env, arms[i].pat) {
      Some(env2) => return Some(MatchResult::{ body: arms[i].body, env: env2, })
      None => ()
    }
    i = i + 1
  }
  None
}

///|
/// One arm: extend the environment when the pattern matches, else `None`.
///
/// Mirrors upstream `eval_aux_arm`: a constructor pattern binds the matched
/// value first and then each field; a constructor name that is not part of the
/// scrutinee's type acts as a variable pattern (conservative compatibility).
fn Compiler::eval_arm(
  self : Compiler,
  head : Val,
  env : Env,
  pat : PatternDetail,
) -> Env? raise NbeError {
  match pat {
    PDAny => Some(env.prepend(head))
    PDBind(_) => Some(env.prepend(head))
    PDCon(name, subs) =>
      match head {
        SumCase(typ, case_name, datas) => {
          let typ2 = self.force(typ)
          match typ2 {
            Sum(_, _, ctors) => {
              let mut in_type = false
              let mut c = 0
              while c < ctors.length() {
                if ctors[c] == name {
                  in_type = true
                }
                c = c + 1
              }
              if !in_type {
                Some(env.prepend(head))
              } else if case_name != name {
                None
              } else if subs.length() != datas.length() {
                None
              } else {
                let mut cur = env.prepend(head)
                let mut i = 0
                while i < datas.length() {
                  let v = self.force(datas[i].value)
                  match self.eval_arm(v, cur, subs[i]) {
                    Some(e) => cur = e
                    None => return None
                  }
                  i = i + 1
                }
                Some(cur)
              }
            }
            _ => None
          }
        }
        _ => None
      }
  }
}
