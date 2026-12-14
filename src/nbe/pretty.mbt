///|
/// Rendering of core terms for diagnostics and tests.
///
/// De Bruijn indices are resolved against the binder stack, which is this
/// port's equivalent of upstream `rename` (indices become readable names).
fn binder_text(name : String, icit : Icit) -> String {
  match icit {
    Icit::Expl => name
    Icit::Impl => "[" + name + "]"
  }
}

///|
fn write_tm(sb : StringBuilder, stack : Array[String], tm : Tm) -> Unit {
  match tm {
    Var(ix) => {
      let depth = stack.length()
      let slot = depth - ix.index - 1
      if slot >= 0 && slot < depth {
        sb.write_string(stack[slot])
      } else {
        sb.write_string("#" + ix.index.to_string())
      }
    }
    Decl(name) => sb.write_string(name)
    Obj(t, field) => {
      write_tm(sb, stack, t)
      sb.write_string("." + field)
    }
    Lam(name, icit, body) => {
      sb.write_string("fun " + binder_text(name, icit) + " => ")
      stack.push(name)
      write_tm(sb, stack, body)
      stack.pop() |> ignore
    }
    App(f, a, icit) => {
      sb.write_string("(")
      write_tm(sb, stack, f)
      sb.write_string(" ")
      match icit {
        Icit::Expl => write_tm(sb, stack, a)
        Icit::Impl => {
          sb.write_string("[")
          write_tm(sb, stack, a)
          sb.write_string("]")
        }
      }
      sb.write_string(")")
    }
    U(n) => sb.write_string("Type " + n.to_string())
    Pi(name, icit, a, b) => {
      match icit {
        Icit::Expl => sb.write_string("(" + name + " : ")
        Icit::Impl => sb.write_string("[" + name + " : ")
      }
      write_tm(sb, stack, a)
      match icit {
        Icit::Expl => sb.write_string(") -> ")
        Icit::Impl => sb.write_string("] -> ")
      }
      stack.push(name)
      write_tm(sb, stack, b)
      stack.pop() |> ignore
    }
    Let(name, ty, value, body) => {
      sb.write_string("let " + name + " : ")
      write_tm(sb, stack, ty)
      sb.write_string(" = ")
      write_tm(sb, stack, value)
      sb.write_string(" in ")
      stack.push(name)
      write_tm(sb, stack, body)
      stack.pop() |> ignore
    }
    LiteralType => sb.write_string("LiteralType")
    LiteralIntro(s) => sb.write_string("\"" + s + "\"")
    Prim(name) => sb.write_string("#" + name)
  }
}

///|
/// Render a core term with readable binder names.
pub fn Tm::pretty(self : Tm) -> String {
  let sb = StringBuilder()
  let stack : Array[String] = []
  write_tm(sb, stack, self)
  sb.to_string()
}
