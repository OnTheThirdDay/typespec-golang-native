// Which Go type and codec hold each numeric scalar (Plan), and the proofs that every value
// arrives unchanged (floats rounded only where TypeSpec's float is held as a float64), that
// numbers outside the Go type are refused rather than wrapped, and that what Go writes reads back.
module Scalars {
  import opened Spec
  import opened ScalarSpec
  import GoModel

  // The number type of a wire.
  function WireOf(w: Scalar): Option<Wire> {
    match w
    case Int(Int32) => Some(WInt(GoModel.Int32))
    case Int(Int64) => Some(WInt(GoModel.Int64))
    case Integer => Some(WInt(GoModel.Int64))
    case SafeInt => Some(WInt(GoModel.Int64))
    case Float32 => Some(WFloat(true))
    case Float64 => Some(WFloat(false))
    case Float => Some(WFloat(false))
    case _ => None
  }

  // bounded: TypeSpec's integer is held as an int64 (option integer-int64). None: the encoding
  // does not apply to the scalar.
  function Plan(s: Scalar, e: Enc, bounded: bool): Option<Rep> {
    var asString := e.AsString?;
    if e.Plain? || e.AsString? then
      match s
      case Int(k) => Some(Number(GoModel.GoInt(k), asString))
      case SafeInt => Some(Number(GoModel.GoInt(GoModel.Int64), asString))
      case Integer => Some(Number(if bounded then GoModel.GoInt(GoModel.Int64) else GoModel.GoBig(GoModel.Integer), asString))
      case Float32 => Some(Number(GoModel.GoFloat(true), asString))
      case Float64 => Some(Number(GoModel.GoFloat(false), asString))
      case Float => Some(Number(GoModel.GoFloat(false), asString))
      case Numeric => Some(Number(GoModel.GoBig(GoModel.Decimal), asString))
      case Decimal128 => Some(Number(GoModel.GoBig(GoModel.Decimal), asString))
      case _ => None
    else match (s, e)
      case (Instant, UnixSeconds(w)) =>
        var wire := WireOf(w);
        if wire.Some? && wire.value.WInt? then Some(InstantIn(wire.value.k)) else None
      case (Duration, Units(ns, w)) =>
        var wire := WireOf(w);
        if (ns == 1_000_000_000 || ns == 1_000_000) && wire.Some? then Some(DurationIn(ns, wire.value)) else None
      case _ => None
  }

  // The values the wire of the representation carries: within the range of an integer wire,
  // whole numbers of the unit, and floats that neither overflow nor become zero.
  ghost predicate Carried(r: Rep, s: Scalar, e: Enc, x: real) {
    match r
    case Number(GoInt(k), _) => InRange(k, x)
    case Number(GoFloat(f32), _) => var y := RoundBinary(f32, x); y.Fin? && (y.x == 0.0 ==> x == 0.0)
    case Number(_, _) => true
    case InstantIn(k) => InRange(k, x)
    case DurationIn(u, WInt(k)) => InRange(k, WireValue(e, x))
    case DurationIn(u, WFloat(_)) => true
  }

  // ------------------------------------------------------------------ arithmetic

  lemma SecondsNanos(x: real)
    ensures Seconds(Nanos(x)) == x
  { reveal Seconds(), Nanos(); }

  lemma NanosSeconds(n: real)
    ensures Nanos(Seconds(n)) == n
  { reveal Seconds(), Nanos(); }

  lemma TimesPer(n: real, u: nat)
    requires u > 0
    ensures Times(Per(n, u), u) == n
  { reveal Times(), Per(); }

  lemma WholeNanos(v: real)
    requires IsInteger(v)
    ensures IsInteger(Nanos(v))
  {
    reveal Nanos();
    var n := v.Floor * 1_000_000_000;
    assert v == v.Floor as real;
    assert n as real == v.Floor as real * 1_000_000_000.0;
    assert Nanos(v) == n as real;
  }

  // ------------------------------------------------------------------ the theorems

  // Every value of the scalar that the wire carries arrives as itself (TypeSpec's float rounded
  // to a float64).
  lemma Faithful(s: Scalar, e: Enc, bounded: bool, x: real, t: string)
    requires Plan(s, e, bounded).Some? && Domain(s, x) && Carried(Plan(s, e, bounded).value, s, e, x)
    requires Val(t) == Some(WireValue(e, x)) && ExactText(t)
    ensures Decode(Plan(s, e, bounded).value, t).Some? && ScalarSpec.Holds(s, x, Decode(Plan(s, e, bounded).value, t).value)
  {
    var r := Plan(s, e, bounded).value;
    match r
    case Number(GoFloat(f32), _) =>
      if s.Float32? || s.Float64? { assert RoundBinary(f32, x) == Fin(x); }
    case DurationIn(u, w) =>
      TimesPer(Nanos(x), u);
      SecondsNanos(x);
    case _ =>
  }

  // Decoding never changes a number: Go holds the value the wire stands for, rounded only when
  // Go holds it as a float. A number outside the Go type is refused.
  lemma NoSilentChange(s: Scalar, e: Enc, bounded: bool, t: string)
    requires Plan(s, e, bounded).Some? && Decode(Plan(s, e, bounded).value, t).Some?
    ensures var r, y, v := Plan(s, e, bounded).value, Decode(Plan(s, e, bounded).value, t).value, Val(t).value;
            if r.Number? && r.t.GoFloat? then RoundBinary(r.t.f32, v) == Fin(y) else y == FromWire(e, v)
    ensures GoHolds(Plan(s, e, bounded).value, Decode(Plan(s, e, bounded).value, t).value)
  {
    var r := Plan(s, e, bounded).value;
    var v := Val(t).value;
    match r
    case Number(GoFloat(f32), _) =>
      RoundIdempotent(f32, v);
    case DurationIn(u, _) =>
      NanosSeconds(Times(v, u));
    case InstantIn(_) =>
      WholeNanos(v);
    case _ =>
  }

  // What Go writes reads back as the same value.
  lemma WriteRead(r: Rep, y: real, t: string)
    requires GoHolds(r, y) && Writes(r, y, t)
    ensures Decode(r, t) == Some(y)
  {
    match r
    case DurationIn(u, WInt(k)) =>
      TimesPer(Nanos(y), u);
      SecondsNanos(y);
    case _ =>
  }

  // The value that is decoded is the one the constraint proofs take (GoModel.Decodes), so the
  // checks of ValidateWith see the number that was sent.
  lemma AgreesWithValidation(s: Scalar, e: Enc, bounded: bool, t: string)
    requires (e.Plain? || e.AsString?) && Plan(s, e, bounded).Some? && Decode(Plan(s, e, bounded).value, t).Some?
    ensures var r, y := Plan(s, e, bounded).value, Decode(Plan(s, e, bounded).value, t).value;
            r.Number? && GoModel.Decodes(r.t, Spec.VNumber(Val(t).value), GoValueOf(r.t, y))
  {}

  function GoValueOf(t: GoModel.GoType, y: real): GoModel.GoValue {
    match t
    case GoInt(_) => GoModel.GInt(y.Floor)
    case GoFloat(_) => GoModel.GFloat(y)
    case _ => GoModel.GBig(y)
  }

  // The wire does not narrow the encoding: every number of the TypeSpec wire type is carried
  // (TypeSpec's integer as a wire is held as an int64, and larger numbers are refused).
  lemma WireFits(s: Scalar, e: Enc, bounded: bool, x: real)
    requires Plan(s, e, bounded).Some? && (e.UnixSeconds? || e.Units?)
    requires Domain(s, x) && Domain(e.wire, WireValue(e, x))
    requires e.wire.Integer? ==> InRange(GoModel.Int64, WireValue(e, x))
    ensures Carried(Plan(s, e, bounded).value, s, e, x)
  {}

  // Every scalar that TypeSpec writes as a number gets a representation; only foreign encodings
  // are refused.
  lemma PlanTotal(s: Scalar, bounded: bool)
    requires !s.Instant? && !s.Duration?
    ensures Plan(s, Plain, bounded).Some? && Plan(s, AsString, bounded).Some?
  {}

  // Every value of a numeric scalar fits its Go type: none is refused for its range.
  lemma RangesFit(s: Scalar, bounded: bool, x: real)
    requires !s.Instant? && !s.Duration? && !s.Float? && Domain(s, x) && !(s.Integer? && bounded)
    ensures Carried(Plan(s, Plain, bounded).value, s, Plain, x)
  {
    if s.Float32? || s.Float64? {
      var f32 := s.Float32?;
      assert RoundBinary(f32, x) == Fin(x);
    }
  }
}
