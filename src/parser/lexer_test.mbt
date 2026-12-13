///|
/// Render a token stream as a space-separated list of token descriptions.
fn lex_kinds(src : String) -> String {
  let toks = @parser.lex(src)
  let sb = StringBuilder()
  let mut i = 0
  while i < toks.length() {
    if i > 0 {
      sb.write_char(' ')
    }
    sb.write_string(toks[i].kind.describe())
    i = i + 1
  }
  sb.to_string()
}

///|
test "basic declaration tokens" {
  inspect(
    lex_kinds("def x = 1"),
    content=(
      #|`def` identifier `=` number
    ),
  )
}

///|
test "newlines become EndLine tokens" {
  inspect(
    lex_kinds("def x = 1\ndef y = 2"),
    content=(
      #|`def` identifier `=` number newline `def` identifier `=` number
    ),
  )
}

///|
test "multi-character operators lex as one token" {
  inspect(
    lex_kinds("a -> b"),
    content=(
      #|identifier `->` identifier
    ),
  )
  inspect(
    lex_kinds("a => b"),
    content=(
      #|identifier `=>` identifier
    ),
  )
  inspect(
    lex_kinds("x := y"),
    content=(
      #|identifier `:=` identifier
    ),
  )
}

///|
test "backslash is the lambda token" {
  inspect(
    lex_kinds("\\x => x"),
    content=(
      #|`\` identifier `=>` identifier
    ),
  )
}

///|
test "string literal keeps escapes and is not split" {
  inspect(
    lex_kinds("\"hello world\""),
    content=(
      #|string
    ),
  )
  inspect(
    lex_kinds("\"a\\\\\"b\""),
    content=(
      #|string identifier operator
    ),
  )
}

///|
test "macro metavariables carry the dollar sign" {
  let toks = @parser.lex("$x $foo1")
  inspect(
    toks[0].kind.describe(),
    content=(
      #|macro identifier
    ),
  )
  inspect(
    toks[0].text,
    content=(
      #|$x
    ),
  )
  inspect(
    toks[1].text,
    content=(
      #|$foo1
    ),
  )
}

///|
test "lone underscore is a hole but _1 is an identifier" {
  inspect(
    lex_kinds("_"),
    content=(
      #|`_`
    ),
  )
  inspect(
    lex_kinds("_1"),
    content=(
      #|identifier
    ),
  )
  inspect(
    lex_kinds("_l0"),
    content=(
      #|identifier
    ),
  )
}

///|
test "numbers are greedy digit runs" {
  let toks = @parser.lex("123")
  inspect(
    toks.length(),
    content=(
      #|1
    ),
  )
  inspect(
    toks[0].kind.describe(),
    content=(
      #|number
    ),
  )
  inspect(
    toks[0].text,
    content=(
      #|123
    ),
  )
}

///|
test "verilog sized literal is num op ident" {
  inspect(
    lex_kinds("8'h2A"),
    content=(
      #|number operator identifier
    ),
  )
}

///|
test "verilog concat and reduction atoms" {
  inspect(
    lex_kinds("{a, b}"),
    content=(
      #|`{` identifier `,` identifier `}`
    ),
  )
  inspect(
    lex_kinds("&a |b ^c"),
    content=(
      #|operator identifier operator identifier operator identifier
    ),
  )
}

///|
test "preprocess strips comments but keeps offsets and newlines" {
  let src = "def x = 1 // trailing\ndef y = 2"
  let out = @parser.preprocess(src)
  inspect(
    out,
    content=(
      #|def x = 1            
      #|def y = 2
    ),
  )
  inspect(
    out.length(),
    content=(
      #|31
    ),
  )
}

///|
test "preprocess leaves comments inside strings alone" {
  let src = "def u = \"http://example\" // gone"
  let out = @parser.preprocess(src)
  inspect(
    out,
    content=(
      #|def u = "http://example"        
    ),
  )
}

///|
test "preprocess keeps block comments from swallowing code past it" {
  let src = "/* a */def x = 1"
  inspect(
    @parser.preprocess(src),
    content=(
      #|       def x = 1
    ),
  )
}
