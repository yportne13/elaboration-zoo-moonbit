/// Abstract syntax tree of the Typort surface language.
///
/// Port of `src/L13a_hybrid/parser/syntax.rs`. `Raw` is pre-elaboration syntax
/// (holes, implicit arguments, desugared operators); declaration nodes carry
/// every parameter list the elaborator will need.

///|
/// Explicit or implicit argument.
#derive(Eq)
pub(all) enum Icit {
  Impl
  Expl
}

///|
/// A name together with where it came from.
pub(all) struct Spanned {
  span : Span
  text : String
}

///|
/// Argument position for application nodes.
pub(all) enum Either {
  /// `[name = arg]`: bind the implicit argument named `name`.
  Name(Spanned)
  /// Positional (explicit or implicit) argument.
  Icit(Icit)
}

///|
/// Binder of a function, constructor or pi type.
pub(all) struct Binder {
  name : Spanned
  ty : Raw
  icit : Icit
}

///|
/// One `case` arm of a match.
pub(all) struct MatchArm {
  pat : Pattern
  body : Raw
}

///|
/// Pre-elaboration term.
pub(all) enum Raw {
  /// Pre-checked item index; only the elaborator produces it. (Feature #5
  /// Phase A carrier.)
  Quoted(Int32)
  Var(Spanned)
  /// Projection / qualified name: `recv.field`.
  Obj(Raw, Spanned)
  Lam(Spanned, Either, Raw)
  App(Raw, Raw, Either)
  /// Universe `Type n`.
  U(Int32)
  Pi(Spanned, Icit, Raw, Raw)
  Let(Spanned, Raw, Raw, Raw)
  Hole
  LiteralIntro(Spanned)
  Match(Raw, Array[MatchArm])
  /// Sum type value: name, arguments, cases, level.
  Sum(Spanned, Array[Binder], Array[Spanned], Int32)
  /// Constructor value: type, case name, data.
  SumCase(Raw, Spanned, Array[Binder])
}

///|
/// Pattern of a `case` arm.
pub(all) enum Pattern {
  Any(Span, Icit)
  Con(Spanned, Array[Pattern], Icit)
  /// Named implicit pattern argument `[name = p]` (feature #15).
  Named(Spanned, Pattern)
}

///|
/// Declarations.
pub(all) enum Decl {
  Def(DefDecl)
  Println(Raw)
  Enum(EnumDecl)
  Trait(TraitDecl)
  Derive(DeriveDecl)
  Class(ClassDecl)
  Impl(ImplDecl)
}

///|
/// `def name(params) : ret = body` (also method and static-method forms).
pub(all) struct DefDecl {
  name : Spanned
  params : Array[Binder]
  ret_type : Raw
  body : Raw
}

///|
/// One constructor of an enum.
pub(all) struct EnumCase {
  name : Spanned
  args : Array[Binder]
  ret : Raw?
}

///|
/// `enum Name[params] { cases }` (also `struct`, desugared to one case).
pub(all) struct EnumDecl {
  name : Spanned
  params : Array[Binder]
  cases : Array[EnumCase]
}

///|
/// Associated-type declaration inside a trait: `type Elem [= default]`.
pub(all) struct AssocDef {
  name : String
  default : Raw?
}

///|
/// One method signature of a trait.
pub(all) struct TraitMethod {
  name : Spanned
  params : Array[Binder]
  ret : Raw
  default_body : Raw?
}

///|
/// `trait Name[params] : Supers { ... }`.
pub(all) struct TraitDecl {
  name : Spanned
  supertraits : Array[Spanned]
  assoc_defaults : Array[AssocDef]
  params : Array[Binder]
  methods : Array[TraitMethod]
}

///|
/// `#[derive(A, B)] decl`.
pub(all) struct DeriveDecl {
  traits : Array[Spanned]
  decl : Decl
}

///|
/// Trait applied in a class header.
pub(all) struct ClassTrait {
  name : Spanned
  args : Array[Raw]
}

///|
/// Item inside a class body.
pub(all) enum ClassItem {
  Field(Spanned, Raw?, Raw)
  Method(Decl, Bool)
  Stmt(Raw)
}

///|
/// `class Name(params) impl T[A] { items }`.
pub(all) struct ClassDecl {
  name : Spanned
  params : Array[Binder]
  traits : Array[ClassTrait]
  items : Array[ClassItem]
}

///|
/// `impl Trait for T { ... }` or inherent `impl T { ... }`.
pub(all) struct ImplDecl {
  name : Raw
  params : Array[Binder]
  trait_name : Spanned
  trait_params : Array[Raw]
  methods : Array[Decl]
  assoc : Array[AssocDef]
  statics : Array[Decl]
  from_class : Bool
  need_create : Bool
}
