///|
fn v(i : Int32) -> @nbe.Tm {
  @nbe.Tm::Var(@nbe.Ix::{ index: i, })
}

///|
fn id_lam(name : String) -> @nbe.Tm {
  @nbe.Tm::Lam(name, @nbe.Icit::Expl, v(0))
}

///|
fn nf(tm : @nbe.Tm) -> String {
  let c = @nbe.Compiler::new()
  try! c.normalize(tm).pretty()
}

///|
test "beta reduction applies a lambda to an argument" {
  inspect(
    nf(@nbe.Tm::App(id_lam("x"), id_lam("y"), @nbe.Icit::Expl)),
    content=(
      #|fun y => y
    ),
  )
}

///|
test "church numeral applied twice to the identity" {
  let two = @nbe.Tm::Lam(
    "f",
    @nbe.Icit::Expl,
    @nbe.Tm::Lam(
      "x",
      @nbe.Icit::Expl,
      @nbe.Tm::App(
        v(1),
        @nbe.Tm::App(v(1), v(0), @nbe.Icit::Expl),
        @nbe.Icit::Expl,
      ),
    ),
  )
  let tm = @nbe.Tm::App(
    @nbe.Tm::App(two, id_lam("y"), @nbe.Icit::Expl),
    id_lam("z"),
    @nbe.Icit::Expl,
  )
  inspect(
    nf(tm),
    content=(
      #|fun z => z
    ),
  )
}

///|
test "let binds and reduces away" {
  let tm = @nbe.Tm::Let("x", @nbe.Tm::U(0), id_lam("y"), v(0))
  inspect(
    nf(tm),
    content=(
      #|fun y => y
    ),
  )
}

///|
test "a global definition unfolds" {
  let c = @nbe.Compiler::new()
  c.add_decl(
    "id",
    @nbe.Val::Lam("x", @nbe.Icit::Expl, @nbe.Closure::{
      env: @nbe.ENil,
      body: v(0),
    }),
  )
  let n = c.normalize(
    @nbe.Tm::App(@nbe.Tm::Decl("id"), id_lam("z"), @nbe.Icit::Expl),
  )
  inspect(
    n.pretty(),
    content=(
      #|fun z => z
    ),
  )
}

///|
test "pi types quote binder and codomain" {
  inspect(
    nf(@nbe.Tm::Pi("A", @nbe.Icit::Expl, @nbe.Tm::U(0), @nbe.Tm::U(1))),
    content=(
      #|(A : Type 0) -> Type 1
    ),
  )
}

///|
test "a free global applied to an argument stays neutral" {
  inspect(
    nf(@nbe.Tm::App(@nbe.Tm::Decl("f"), @nbe.Tm::Decl("a"), @nbe.Icit::Expl)),
    content=(
      #|(f a)
    ),
  )
}

///|
test "self-referential global does not loop" {
  let c = @nbe.Compiler::new()
  c.add_decl("loop", @nbe.Val::Decl("loop", @nbe.SNil))
  let forced = try! c.force(@nbe.Val::Decl("loop", @nbe.SNil))
  let tag = match forced {
    @nbe.Val::Decl(n, _) => "decl " + n
    _ => "other"
  }
  inspect(
    tag,
    content=(
      #|decl loop
    ),
  )
}

///|
test "unbound de Bruijn index reports an error" {
  let c = @nbe.Compiler::new()
  let outcome = try {
    let _v = c.eval(@nbe.ENil, v(0))
    "no error"
  } catch {
    _ => "error"
  }
  inspect(
    outcome,
    content=(
      #|error
    ),
  )
}

///|
fn nat_val() -> @nbe.Val {
  @nbe.Val::Sum("Nat", [], ["zero", "succ"])
}

///|
fn nat_ctor_decls(c : @nbe.Compiler) -> Unit {
  c.add_decl("Nat", nat_val())
  c.add_decl("zero", @nbe.Val::SumCase(nat_val(), "zero", []))
  c.add_decl(
    "succ",
    @nbe.Val::Lam("n", @nbe.Icit::Expl, @nbe.Closure::{
      env: @nbe.ENil,
      body: @nbe.Tm::SumCase(@nbe.SumCaseTm::{
        typ: @nbe.Tm::Decl("Nat"),
        case_name: "succ",
        datas: [
          @nbe.SumData::{ name: "n", value: v(0), icit: @nbe.Icit::Expl, },
        ],
      }),
    }),
  )
}

///|
fn trivial_match(scrut : @nbe.Tm) -> @nbe.Tm {
  @nbe.Tm::Match(scrut, [
    @nbe.MatchArm::{ pat: @nbe.PatternDetail::PDAny, body: v(0), },
  ])
}

///|
test "constructor values are neutral data" {
  let c = @nbe.Compiler::new()
  nat_ctor_decls(c)
  let n = try! c.normalize(
    @nbe.Tm::App(@nbe.Tm::Decl("succ"), @nbe.Tm::Decl("zero"), @nbe.Icit::Expl),
  )
  inspect(
    n.pretty(),
    content=(
      #|enum Nat { zero succ }#succ enum Nat { zero succ }#zero
    ),
  )
}

///|
test "projection finds a constructor field" {
  let c = @nbe.Compiler::new()
  nat_ctor_decls(c)
  let n = try! c.normalize(
    @nbe.Tm::Obj(
      @nbe.Tm::App(
        @nbe.Tm::Decl("succ"),
        @nbe.Tm::Decl("zero"),
        @nbe.Icit::Expl,
      ),
      "n",
    ),
  )
  inspect(
    n.pretty(),
    content=(
      #|enum Nat { zero succ }#zero
    ),
  )
}

///|
test "wildcard match returns the scrutinee" {
  let c = @nbe.Compiler::new()
  nat_ctor_decls(c)
  let n = try! c.normalize(
    trivial_match(
      @nbe.Tm::App(
        @nbe.Tm::Decl("succ"),
        @nbe.Tm::Decl("zero"),
        @nbe.Icit::Expl,
      ),
    ),
  )
  inspect(
    n.pretty(),
    content=(
      #|enum Nat { zero succ }#succ enum Nat { zero succ }#zero
    ),
  )
}

///|
test "constructor pattern extracts the field" {
  let c = @nbe.Compiler::new()
  nat_ctor_decls(c)
  let arms = [
    @nbe.MatchArm::{ pat: @nbe.PatternDetail::PDCon("zero", []), body: v(0), },
    @nbe.MatchArm::{
      pat: @nbe.PatternDetail::PDCon("succ", [@nbe.PatternDetail::PDBind("n")]),
      body: v(0),
    },
  ]
  let n = try! c.normalize(
    @nbe.Tm::Match(
      @nbe.Tm::App(
        @nbe.Tm::Decl("succ"),
        @nbe.Tm::Decl("zero"),
        @nbe.Icit::Expl,
      ),
      arms,
    ),
  )
  inspect(
    n.pretty(),
    content=(
      #|enum Nat { zero succ }#zero
    ),
  )
}

///|
test "match on a neutral scrutinee stays stuck" {
  let c = @nbe.Compiler::new()
  nat_ctor_decls(c)
  // Arm body is a global, so readback stays in scope. (Arm bodies that
  // reference the match binders are a known readback limitation — see
  // src/nbe/README.md.)
  let arms = [
    @nbe.MatchArm::{
      pat: @nbe.PatternDetail::PDAny,
      body: @nbe.Tm::Decl("zero"),
    },
  ]
  let n = try! c.normalize(@nbe.Tm::Match(@nbe.Tm::Decl("x"), arms))
  inspect(
    n.pretty(),
    content=(
      #|match x { _ => zero | }
    ),
  )
}
