// The checks of single values that are not declared constraints: the range of safeint, finite
// floats, decimal128, and the members of closed enums and literal types.
//
// Trusted: the values of the scalars are in ScalarSpec.Domain; this file models the Go values
// and what the runtime helpers of runtime/validate.go accept. test/values.test.ts runs them.
module ValueSpec {
  import opened Spec
  import GoModel
  import opened ScalarSpec

  // ------------------------------------------------------------------ Go values

  // A Go number: a value, or (in a float32 or float64) NaN or an infinity, which an application
  // can store although no JSON gives it.
  datatype GoNum = Num(y: real) | NotFinite

  predicate IsFloat(r: Rep) { r.Number? && r.t.GoFloat? }

  // g is a value of the Go type of r.
  ghost predicate GoValue(r: Rep, g: GoNum) {
    if g.NotFinite? then IsFloat(r) else GoHolds(r, g.y)
  }

  // ------------------------------------------------------------------ the runtime checks

  // The check generated for a value, besides its declared constraints:
  //   Finite      tsgo.Finite(v, float64(x))
  //   SafeRange   tsgo.SafeInt(v, x)
  //   Dec128      tsgo.Decimal128(v, x)
  datatype Check = NoCheck | Finite | SafeRange | Dec128

  function Abs(x: real): real { if x < 0.0 then -x else x }

  // The number of decimal digits of c (none for 0).
  function Digits(c: nat): nat { if c == 0 then 0 else 1 + Digits(c / 10) }

  // The digits of a decimal as parseDecimalParts gives them (runtime/numbers.go):
  // |x| = 0.d1…dn × 10^exp with d1 and dn not zero; c is the number d1…dn. Zero has no digits.
  ghost predicate Parts(x: real, c: nat, n: nat, exp: int) {
    Digits(c) == n && (c == 0 ==> n == 0 && x == 0.0) && (c > 0 ==> c % 10 != 0)
    && Abs(x) == c as real * Scale(exp - n)
  }

  // tsgo.Decimal128 reports nothing: at most 34 digits, and (unless zero) the adjusted
  // exponent exp - 1 at most 6144 and the last digit at 10^-6176 or above.
  predicate Dec128Accepts(n: nat, exp: int) {
    n <= 34 && (n == 0 || (exp - 1 <= 6144 && exp - n >= -6176))
  }

  // The runtime check reports nothing for g.
  ghost predicate Accepts(k: Check, g: GoNum) {
    match k
    case NoCheck => true
    case Finite => g.Num?
    // const max int64 = 1<<53 - 1; reports x > max || x < -max
    case SafeRange => g.Num? && !(g.y > (Pow2(53) - 1) as real || g.y < -(Pow2(53) - 1) as real)
    case Dec128 => g.Num? && exists c: nat, n: nat, exp: int :: Parts(g.y, c, n, exp) && Dec128Accepts(n, exp)
  }

  // ------------------------------------------------------------------ enums

  // A member of a closed enum or literal type, as TypeSpec gives it: a string, a boolean, an
  // integer, or a number that is not an integer (a float64: TypeSpec refuses fractional
  // literals that a float64 does not hold).
  datatype Lit = LString(s: string) | LBool(b: bool) | LInt(i: int) | LFloat(x: real)

  ghost predicate Float64Lit(l: Lit) {
    l.LFloat? ==> RoundBinary(false, l.x) == Fin(l.x) && !IsInteger(l.x)
  }

  // The Go type of the members.
  datatype Base = BString | BBool | BInt(k: GoModel.IntKind) | BFloat64

  // Go holds the member exactly in the base type: the Go constant base(member) compiles and
  // has the member's value. tsgo.OneOf then accepts exactly the members.
  ghost predicate HeldExactly(b: Base, l: Lit) {
    match (b, l)
    case (BString, LString(_)) => true
    case (BBool, LBool(_)) => true
    case (BInt(k), LInt(i)) => InRange(k, i as real)
    case (BFloat64, LInt(i)) => RoundBinary(false, i as real) == Fin(i as real)
    case (BFloat64, LFloat(x)) => RoundBinary(false, x) == Fin(x)
    case _ => false
  }
}
