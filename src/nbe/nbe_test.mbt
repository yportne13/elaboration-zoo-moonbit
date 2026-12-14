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
