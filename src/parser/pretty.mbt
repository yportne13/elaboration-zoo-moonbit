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
fn write_binders(sb : StringBuilder, bs : Array[Binder]) -> Unit {
  sb.write_string("(")
  let mut i = 0
  while i < bs.length() {
    if i > 0 {
      sb.write_string(", ")
    }
    let b = bs[i]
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
  sb.write_string(")")
}

///|
fn write_def(sb : StringBuilder, d : DefDecl) -> Unit {
  sb.write_string("def " + d.name.text)
  write_binders(sb, d.params)
  sb.write_string(" : ")
  write_raw(sb, d.ret_type)
  sb.write_string(" = ")
  write_raw(sb, d.body)
}

///|
fn write_assoc_list(sb : StringBuilder, assocs : Array[AssocDef]) -> Unit {
  let mut i = 0
  while i < assocs.length() {
    sb.write_string(" type " + assocs[i].name)
    match assocs[i].default {
      Some(d) => {
        sb.write_string(" = ")
        write_raw(sb, d)
      }
      None => ()
    }
    sb.write_string(";")
    i = i + 1
  }
}

///|
fn write_class_item(sb : StringBuilder, item : ClassItem) -> Unit {
  match item {
    ClassItem::Field(n, ty, v) => {
      sb.write_string(" let " + n.text)
      match ty {
        Some(t) => {
          sb.write_string(" : ")
          write_raw(sb, t)
        }
        None => ()
      }
      sb.write_string(" = ")
      write_raw(sb, v)
      sb.write_string(";")
    }
    ClassItem::Method(d, is_static) => {
      sb.write_string(" ")
      if is_static {
        sb.write_string("static ")
      }
      write_decl(sb, d)
      sb.write_string(";")
    }
    ClassItem::Stmt(r) => {
      sb.write_string(" ")
      write_raw(sb, r)
      sb.write_string(";")
    }
  }
}

///|
fn write_decl(sb : StringBuilder, d : Decl) -> Unit {
  match d {
    Decl::Def(def) => write_def(sb, def)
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
    Decl::Trait(t) => {
      sb.write_string("trait " + t.name.text)
      write_binders(sb, t.params)
      if t.supertraits.length() > 0 {
        sb.write_string(" : ")
        let mut i = 0
        while i < t.supertraits.length() {
          if i > 0 {
            sb.write_string(" + ")
          }
          sb.write_string(t.supertraits[i].text)
          i = i + 1
        }
      }
      sb.write_string(" {")
      write_assoc_list(sb, t.assoc_defaults)
      let mut j = 0
      while j < t.methods.length() {
        let m = t.methods[j]
        sb.write_string(" def " + m.name.text)
        write_binders(sb, m.params)
        sb.write_string(" : ")
        write_raw(sb, m.ret)
        match m.default_body {
          Some(b) => {
            sb.write_string(" = ")
            write_raw(sb, b)
          }
          None => ()
        }
        sb.write_string(";")
        j = j + 1
      }
      sb.write_string(" }")
    }
    Decl::Class(c) => {
      sb.write_string("class " + c.name.text)
      write_binders(sb, c.params)
      if c.traits.length() > 0 {
        sb.write_string(" impl ")
        let mut i = 0
        while i < c.traits.length() {
          if i > 0 {
            sb.write_string(", ")
          }
          sb.write_string(c.traits[i].name.text)
          if c.traits[i].args.length() > 0 {
            sb.write_string("[")
            let mut j = 0
            while j < c.traits[i].args.length() {
              if j > 0 {
                sb.write_string(", ")
              }
              write_raw(sb, c.traits[i].args[j])
              j = j + 1
            }
            sb.write_string("]")
          }
          i = i + 1
        }
      }
      sb.write_string(" {")
      let mut k = 0
      while k < c.items.length() {
        write_class_item(sb, c.items[k])
        k = k + 1
      }
      sb.write_string(" }")
    }
    Decl::Impl(imp) => {
      sb.write_string("impl")
      write_binders(sb, imp.params)
      if imp.need_create {
        sb.write_string(" ")
        write_raw(sb, imp.name)
      } else {
        sb.write_string(" " + imp.trait_name.text)
        if imp.trait_params.length() > 0 {
          sb.write_string("[")
          let mut i = 0
          while i < imp.trait_params.length() {
            if i > 0 {
              sb.write_string(", ")
            }
            write_raw(sb, imp.trait_params[i])
            i = i + 1
          }
          sb.write_string("]")
        }
        sb.write_string(" for ")
        write_raw(sb, imp.name)
      }
      sb.write_string(" {")
      write_assoc_list(sb, imp.assoc)
      let mut j = 0
      while j < imp.methods.length() {
        sb.write_string(" ")
        write_decl(sb, imp.methods[j])
        sb.write_string(";")
        j = j + 1
      }
      let mut k = 0
      while k < imp.statics.length() {
        sb.write_string(" static ")
        write_decl(sb, imp.statics[k])
        sb.write_string(";")
        k = k + 1
      }
      sb.write_string(" }")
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
