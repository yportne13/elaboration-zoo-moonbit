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
    Sum(name, params, cases) => {
      sb.write_string("enum " + name)
      let mut i = 0
      while i < params.length() {
        sb.write_string(" ")
        if i > 0 {
          sb.write_string(",")
        }
        sb.write_string(params[i].name + "=")
        write_tm(sb, stack, params[i].value)
        i = i + 1
      }
      sb.write_string(" {")
      let mut j = 0
      while j < cases.length() {
        sb.write_string(" " + cases[j])
        j = j + 1
      }
      sb.write_string(" }")
    }
    SumCase(sc) => {
      write_tm(sb, stack, sc.typ)
      sb.write_string("#" + sc.case_name)
      let mut i = 0
      while i < sc.datas.length() {
        sb.write_string(" ")
        write_tm(sb, stack, sc.datas[i].value)
        i = i + 1
      }
    }
    Match(scrut, arms) => {
      sb.write_string("match ")
      write_tm(sb, stack, scrut)
      sb.write_string(" {")
      let mut i = 0
      while i < arms.length() {
        sb.write_string(" ")
        write_pat(sb, arms[i].pat)
        sb.write_string(" => ")
        write_tm(sb, stack, arms[i].body)
        sb.write_string(" |")
        i = i + 1
      }
      sb.write_string(" }")
    }
  }
}

///|
fn write_pat(sb : StringBuilder, pat : PatternDetail) -> Unit {
  match pat {
    PDAny => sb.write_string("_")
    PDBind(n) => sb.write_string(n)
    PDCon(name, subs) => {
      sb.write_string(name)
      if subs.length() > 0 {
        sb.write_string("(")
        let mut i = 0
        while i < subs.length() {
          if i > 0 {
            sb.write_string(", ")
          }
          write_pat(sb, subs[i])
          i = i + 1
        }
        sb.write_string(")")
      }
    }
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
