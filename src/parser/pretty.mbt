///|
/// Compact, unambiguous rendering of the AST.
///
/// Everything is written into a `StringBuilder`: every function here returns
/// `Unit`, so no arm of a match ever leaves a value to be discarded.
fn write_binder(sb : StringBuilder, name : String, icit : Either) -> Unit {
  match icit {
    Either::Name(n) => sb.write_string("[" + n.text + " = " + name + "]")
    Either::Icit(Icit::Expl) => sb.write_string(name)
    Either::Icit(Icit::Impl) => sb.write_string("[" + name + "]")
  }
}

///|
fn write_arg(sb : StringBuilder, icit : Either) -> Unit {
  match icit {
    Either::Name(n) => sb.write_string("[" + n.text + " = ")
    Either::Icit(Icit::Expl) => ()
    Either::Icit(Icit::Impl) => sb.write_string("[")
  }
}

///|
fn close_arg(sb : StringBuilder, icit : Either) -> Unit {
  match icit {
    Either::Name(_) => sb.write_string("]")
    Either::Icit(Icit::Expl) => ()
    Either::Icit(Icit::Impl) => sb.write_string("]")
  }
}

///|
fn write_pattern(sb : StringBuilder, pat : Pattern) -> Unit {
  match pat {
    Pattern::Any(_, icit) =>
      match icit {
        Icit::Impl => sb.write_string("[_]")
        Icit::Expl => sb.write_string("_")
      }
    Pattern::Named(n, p) => {
      sb.write_string("[" + n.text + "=")
      write_pattern(sb, p)
      sb.write_string("]")
    }
    Pattern::Con(n, subs, icit) => {
      if icit == Icit::Impl {
        sb.write_string("[")
      }
      sb.write_string(n.text)
      if subs.length() > 0 {
        sb.write_string("(")
        let mut i = 0
        while i < subs.length() {
          if i > 0 {
            sb.write_string(", ")
          }
          write_pattern(sb, subs[i])
          i = i + 1
        }
        sb.write_string(")")
      }
      if icit == Icit::Impl {
        sb.write_string("]")
      }
    }
  }
}

///|
/// Render a pattern.
pub fn Pattern::pretty(self : Pattern) -> String {
  let sb = StringBuilder()
  write_pattern(sb, self)
  sb.to_string()
}

///|
fn write_raw(sb : StringBuilder, r : Raw) -> Unit {
  match r {
    Raw::Quoted(i) => sb.write_string("?" + i.to_string())
    Raw::Var(v) => sb.write_string(v.text)
    Raw::Obj(a, f) => {
      write_raw(sb, a)
      sb.write_string("." + f.text)
    }
    Raw::Lam(x, icit, b) => {
      sb.write_string("fun ")
      write_binder(sb, x.text, icit)
      sb.write_string(" => ")
      write_raw(sb, b)
    }
    Raw::App(f, a, icit) => {
      sb.write_string("(")
      write_raw(sb, f)
      sb.write_string(" ")
      write_arg(sb, icit)
      write_raw(sb, a)
      close_arg(sb, icit)
      sb.write_string(")")
    }
    Raw::U(n) => sb.write_string("Type " + n.to_string())
    Raw::Pi(x, icit, a, b) => {
      match icit {
        Icit::Impl => sb.write_string("[" + x.text + " : ")
        Icit::Expl => sb.write_string("(" + x.text + " : ")
      }
      write_raw(sb, a)
      match icit {
        Icit::Impl => sb.write_string("] -> ")
        Icit::Expl => sb.write_string(") -> ")
      }
      write_raw(sb, b)
    }
    Raw::Let(x, ty, v, body) => {
      sb.write_string("let " + x.text)
      match ty {
        Raw::Hole => ()
        other => {
          sb.write_string(" : ")
          write_raw(sb, other)
        }
      }
      sb.write_string(" = ")
      write_raw(sb, v)
      sb.write_string(" in ")
      write_raw(sb, body)
    }
    Raw::Hole => sb.write_string("_")
    Raw::LiteralIntro(s) => sb.write_string("\"" + s.text + "\"")
    Raw::Match(scrut, arms) => {
      sb.write_string("match ")
      write_raw(sb, scrut)
      sb.write_string(" {")
      let mut i = 0
      while i < arms.length() {
        sb.write_string(" ")
        write_pattern(sb, arms[i].pat)
        sb.write_string(" => ")
        write_raw(sb, arms[i].body)
        sb.write_string(" |")
        i = i + 1
      }
      sb.write_string(" }")
    }
    Raw::Sum(n, _, cases, lvl) =>
      sb.write_string(
        "sum " +
        n.text +
        " {" +
        cases.length().to_string() +
        "}@" +
        lvl.to_string(),
      )
    Raw::SumCase(typ, name, datas) => {
      sb.write_string("case " + name.text + " of ")
      write_raw(sb, typ)
      sb.write_string("(" + datas.length().to_string() + ")")
    }
  }
}

///|
/// Render a pre-elaboration term.
pub fn Raw::pretty(self : Raw) -> String {
  let sb = StringBuilder()
  write_raw(sb, self)
  sb.to_string()
}

///|
fn write_decl(sb : StringBuilder, d : Decl) -> Unit {
  match d {
    Decl::Def(def) => {
      sb.write_string("def " + def.name.text + "(")
      let mut i = 0
      while i < def.params.length() {
        if i > 0 {
          sb.write_string(", ")
        }
        let b = def.params[i]
        match b.icit {
          Icit::Impl => {
            sb.write_string("[" + b.name.text)
            match b.ty {
              Raw::Hole => ()
              t => {
                sb.write_string(": ")
                write_raw(sb, t)
              }
            }
            sb.write_string("]")
          }
          Icit::Expl => {
            sb.write_string(b.name.text + " : ")
            write_raw(sb, b.ty)
          }
        }
        i = i + 1
      }
      sb.write_string(") : ")
      write_raw(sb, def.ret_type)
      sb.write_string(" = ")
      write_raw(sb, def.body)
    }
    Decl::Println(r) => {
      sb.write_string("println ")
      write_raw(sb, r)
    }
    Decl::Enum(e) => {
      sb.write_string("enum " + e.name.text + " {")
      let mut i = 0
      while i < e.cases.length() {
        if i > 0 {
          sb.write_string(",")
        }
        sb.write_string(" " + e.cases[i].name.text)
        let mut j = 0
        while j < e.cases[i].args.length() {
          let b = e.cases[i].args[j]
          sb.write_string(" " + b.name.text + ": ")
          write_raw(sb, b.ty)
          j = j + 1
        }
        i = i + 1
      }
      sb.write_string(" }")
    }
    Decl::Trait(t) => sb.write_string("trait " + t.name.text)
    Decl::Class(c) => sb.write_string("class " + c.name.text)
    Decl::Impl(imp) => {
      sb.write_string("impl ")
      write_raw(sb, imp.name)
    }
    Decl::Derive(dv) => {
      sb.write_string("#[derive(")
      let mut i = 0
      while i < dv.traits.length() {
        if i > 0 {
          sb.write_string(", ")
        }
        sb.write_string(dv.traits[i].text)
        i = i + 1
      }
      sb.write_string(")] ")
      write_decl(sb, dv.decl)
    }
  }
}

///|
/// Render a declaration.
pub fn Decl::pretty(self : Decl) -> String {
  let sb = StringBuilder()
  write_decl(sb, self)
  sb.to_string()
}
