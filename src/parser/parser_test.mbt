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
