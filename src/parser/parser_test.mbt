///|
/// Parse one declaration and render it.
fn one(src : String) -> String {
  let ds = try! @parser.parse(src)
  if ds.length() == 0 {
    "<none>"
  } else {
    ds[0].pretty()
  }
}

///|
test "def with explicit and implicit parameters" {
  inspect(
    one("def id[A](x: A): A = x"),
    content=(
      #|def id([A], x : A) : A = x
    ),
  )
}

///|
test "application is left associative" {
  inspect(
    one("def f = g a b"),
    content=(
      #|def f() : _ = ((g a) b)
    ),
  )
}

///|
test "multiplication binds tighter than addition" {
  inspect(
    one("def f = a + b * c"),
    content=(
      #|def f() : _ = (a.+ (b.* c))
    ),
  )
}

///|
test "function application binds tighter than operators" {
  inspect(
    one("def f = g a + b"),
    content=(
      #|def f() : _ = ((g a).+ b)
    ),
  )
}

///|
test "comparison and logical operators" {
  inspect(
    one("def f = a < b && c | d"),
    content=(
      #|def f() : _ = (((a.< b).&& c).| d)
    ),
  )
}

///|
test "lambda chain desugars right to left" {
  inspect(
    one("def f = x => y => x"),
    content=(
      #|def f() : _ = fun x => fun y => x
    ),
  )
}

///|
test "implicit lambda binder" {
  inspect(
    one("def f = [x] => x"),
    content=(
      #|def f() : _ = fun [x] => x
    ),
  )
}

///|
test "named implicit lambda binder" {
  inspect(
    one("def f = [n = x] => x"),
    content=(
      #|def f() : _ = fun [n = x] => x
    ),
  )
}

///|
test "pi type carries binder and codomain" {
  inspect(
    one("def f: (x: Nat) -> Nat = x"),
    content=(
      #|def f() : (x : Nat) -> Nat = x
    ),
  )
}

///|
test "implicit pi binder" {
  inspect(
    one("def f: [A: U] -> A -> A = _"),
    content=(
      #|def f() : [A : U] -> (_ : A) -> A = _
    ),
  )
}

///|
test "numeric literal becomes a Nat succ chain" {
  inspect(
    one("def f = 2"),
    content=(
      #|def f() : _ = (Nat.succ (Nat.succ Nat.zero))
    ),
  )
}

///|
test "verilog sized literal" {
  inspect(
    one("def f = 8'h2A"),
    content=(
      #|def f() : _ = ((sizedLit (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ Nat.zero))))))))) (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ Nat.zero)))))))))))))))))))))))))))))))))))))))))))
    ),
  )
}

///|
test "verilog concat desugars to ##" {
  inspect(
    one("def f = {a, b}"),
    content=(
      #|def f() : _ = (a.## b)
    ),
  )
}

///|
test "tuple literal becomes TupleN.mk" {
  inspect(
    one("def f = (a, b)"),
    content=(
      #|def f() : _ = ((Tuple2.mk a) b)
    ),
  )
}

///|
test "call syntax is application" {
  inspect(
    one("def f = g(a, b)"),
    content=(
      #|def f() : _ = ((g a) b)
    ),
  )
}

///|
test "named and positional implicit arguments" {
  inspect(
    one("def f = g[A, b = c]"),
    content=(
      #|def f() : _ = ((g [A]) [b = c])
    ),
  )
}

///|
test "match arms keep patterns" {
  inspect(
    one("def f = match x { case zero => y }"),
    content=(
      #|def f() : _ = match x { zero => y | }
    ),
  )
}

///|
test "enum with parameterised constructors" {
  inspect(
    one("enum Nat {\n  zero\n  succ(n: Nat)\n}"),
    content=(
      #|enum Nat { zero, succ n: Nat }
    ),
  )
}

///|
test "struct desugars to a single-constructor enum" {
  inspect(
    one("struct P { x: Nat }"),
    content=(
      #|enum P { P.mk x: Nat }
    ),
  )
}

///|
test "block with a let is folded into a let chain" {
  inspect(
    one("def f = { let y = x; y }"),
    content=(
      #|def f() : _ = let y = x in y
    ),
  )
}

///|
test "where clause becomes an implicit parameter" {
  inspect(
    one("def f(x: A): B where A: Show = y"),
    content=(
      #|def f(x : A, [_showA: (Show [A])]) : B = y
    ),
  )
}

///|
test "derive attribute wraps the declaration" {
  inspect(
    one("#[derive(Bundle)] struct P { a: Nat }"),
    content=(
      #|#[derive(Bundle)] enum P { P.mk a: Nat }
    ),
  )
}

///|
test "comments are stripped before lexing" {
  inspect(
    one("// leading comment\ndef f = x // trailing\n"),
    content=(
      #|def f() : _ = x
    ),
  )
}

///|
test "two declarations separated by a blank line" {
  let ds = try! @parser.parse("def a = x\n\ndef b = y")
  inspect(
    ds.length(),
    content=(
      #|2
    ),
  )
}

///|
test "leftover tokens are rejected" {
  let outcome = try {
    let _ = @parser.parse("def a = 1 def b = 2")
    "parsed"
  } catch {
    _ => "rejected"
  }
  inspect(
    outcome,
    content=(
      #|rejected
    ),
  )
}

///|
test "trait with a method signature" {
  inspect(
    one("trait Show {\n  def show(x: A): Str\n}"),
    content=(
      #|trait Show() { def show(x : A) : Str; }
    ),
  )
}

///|
test "trait with supertraits" {
  inspect(
    one("trait Ord: Eq + Show {\n  def cmp(x: A, y: A): Nat\n}"),
    content=(
      #|trait Ord() : Eq + Show { def cmp(x : A, y : A) : Nat; }
    ),
  )
}

///|
test "trait method default body" {
  inspect(
    one("trait Show {\n  def show(x: A): Str = x\n}"),
    content=(
      #|trait Show() { def show(x : A) : Str = x; }
    ),
  )
}

///|
test "trait associated type becomes an implicit parameter" {
  inspect(
    one("trait Functor {\n  type Elem\n  def map(x: A): A\n}"),
    content=(
      #|trait Functor([Elem: (outParam Type 0)]) { type Elem; def map(x : A) : A; }
    ),
  )
}

///|
test "trait associated type with default" {
  inspect(
    one("trait Functor {\n  type Elem = Nat\n}"),
    content=(
      #|trait Functor([Elem: (outParam Type 0)]) { type Elem = Nat; }
    ),
  )
}

///|
test "trait with its own implicit parameters" {
  inspect(
    one("trait Show[A] {\n  def show(x: A): Str\n}"),
    content=(
      #|trait Show([A]) { def show(x : A) : Str; }
    ),
  )
}

///|
test "impl for a concrete type" {
  inspect(
    one("impl Show for Nat {\n  def show(x: Nat): Str = x\n}"),
    content=(
      #|impl() Show for Nat { def show(x : Nat) : Str = x; }
    ),
  )
}

///|
test "impl with trait arguments" {
  inspect(
    one("impl Show[Nat] for Bool {\n  def show(x: Bool): Str = x\n}"),
    content=(
      #|impl() Show[Nat] for Bool { def show(x : Bool) : Str = x; }
    ),
  )
}

///|
test "inherent impl" {
  inspect(
    one("impl Nat {\n  def inc(x: Nat): Nat = x\n}"),
    content=(
      #|impl() Nat { def inc(x : Nat) : Nat = x; }
    ),
  )
}

///|
test "class with a field and a method" {
  inspect(
    one("class Adder {\n  let width = 8\n  def add(x: Nat): Nat = x\n}"),
    content=(
      #|class Adder() { let width = (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ (Nat.succ Nat.zero)))))))); def add(x : Nat) : Nat = x; }
    ),
  )
}

///|
test "class with a trait header" {
  inspect(
    one("class Foo impl Show {\n  def show(x: Foo): Str = x\n}"),
    content=(
      #|class Foo() impl Show { def show(x : Foo) : Str = x; }
    ),
  )
}

///|
test "impl with an associated type assignment" {
  inspect(
    one(
      "impl Functor for Nat {\n  type Elem = Nat\n  def map(x: Nat): Nat = x\n}",
    ),
    content=(
      #|impl() Functor for Nat { type Elem = Nat; def map(x : Nat) : Nat = x; }
    ),
  )
}

///|
test "impl with a static method" {
  inspect(
    one("impl Nat {\n  static def mk(x: Nat): Nat = x\n}"),
    content=(
      #|impl() Nat { static def mk(x : Nat) : Nat = x; }
    ),
  )
}

///|
test "simple macro substitution repeats the captured ident" {
  inspect(
    one("macro_rules double { ($x: ident) => { $x $x } }\ndef f = double a"),
    content=(
      #|def f() : _ = (a a)
    ),
  )
}

///|
test "raw fragment captures a whole expression" {
  inspect(
    one("macro_rules par { ($x: raw) => { ( $x ) } }\ndef f = par a + b"),
    content=(
      #|def f() : _ = (a.+ b)
    ),
  )
}

///|
test "nullary macro expands to an atom" {
  inspect(
    one("macro_rules mkzero { () => { Nat.zero } }\ndef f = mkzero"),
    content=(
      #|def f() : _ = Nat.zero
    ),
  )
}

///|
test "macro repetition fans out over captures" {
  inspect(
    one("macro_rules both { ($($x: ident)*) => { $($x)* } }\ndef f = both a b"),
    content=(
      #|def f() : _ = (a b)
    ),
  )
}

///|
test "declaration-level macro expands to a def" {
  let ds = try! @parser.parse(
    "macro_rules alias { ($x: ident) => { def $x = zero } }\nalias two",
  )
  inspect(
    ds.length(),
    content=(
      #|1
    ),
  )
  inspect(
    ds[0].pretty(),
    content=(
      #|def two() : _ = zero
    ),
  )
}

///|
test "macro definitions produce no declarations" {
  let ds = try! @parser.parse("macro_rules r { () => { zero } }")
  inspect(
    ds.length(),
    content=(
      #|0
    ),
  )
}
