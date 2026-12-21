// What a numeric scalar means, and what the Go codecs of numbers do.
//
// Trusted: this is the specification of Scalars.dfy, with a model of the numeric codecs of the
// runtime (runtime/codec.go, runtime/scalars.go). test/scalars.test.ts compares the model with
// the codecs on random and boundary numbers.
module ScalarSpec {
  import opened Spec
  import GoModel

  // TypeSpec's numeric scalars, and the instants and durations that are written as numbers.
  datatype Scalar =
    | Int(k: GoModel.IntKind)   // int8 … uint64
    | SafeInt
    | Integer
    | Float32
    | Float64
    | Float
    | Numeric                   // numeric and decimal
    | Decimal128
    | Instant                   // utcDateTime, offsetDateTime
    | Duration

  // @encode: none, as a string, as seconds since 1970 in the type wire, or as a number of units
  // of ns nanoseconds (seconds or milliseconds) in the type wire.
  datatype Enc = Plain | AsString | UnixSeconds(wire: Scalar) | Units(ns: nat, wire: Scalar)

  // ------------------------------------------------------------------ values

  predicate IsInteger(x: real) { x == x.Floor as real }

  const MaxSafe: int := 0x1F_FFFF_FFFF_FFFF  // 2^53 - 1

  // The unit arithmetic, kept opaque so the solver does not unfold products everywhere; the
  // lemmas of Scalars.dfy reveal them.
  opaque function Nanos(x: real): real { x * 1_000_000_000.0 }        // seconds to nanoseconds
  opaque function Seconds(n: real): real { n / 1_000_000_000.0 }      // nanoseconds to seconds
  opaque function Times(v: real, u: nat): real { v * u as real }      // v units of u nanoseconds
  opaque function Per(n: real, u: nat): real { if u == 0 then 0.0 else n / u as real }  // n ns in units

  // 10^q for any integer q.
  function Scale(q: int): real {
    if q >= 0 then Pow10(q) as real else 1.0 / Pow10(-q) as real
  }

  // IEEE 754 decimal128: a coefficient of at most 34 decimal digits times 10^q, with
  // -6176 <= q <= 6111.
  ghost predicate IsDecimal128(x: real) {
    exists c: int, q: int {:trigger DecimalValue(c, q)} :: -(Pow10(34) as int) < c < Pow10(34) && -6176 <= q <= 6111 && x == DecimalValue(c, q)
  }

  // c × 10^q.
  function DecimalValue(c: int, q: int): real { c as real * Scale(q) }

  // The values of a scalar. Instants and durations are in seconds, with nanosecond precision;
  // durations are those of Go's time.Duration. TypeSpec's float and numeric are any decimal.
  ghost predicate Domain(s: Scalar, x: real) {
    match s
    case Int(k) => IsInteger(x) && GoModel.Lo(k) as real <= x <= GoModel.Hi(k) as real
    case SafeInt => IsInteger(x) && -MaxSafe as real <= x <= MaxSafe as real
    case Integer => IsInteger(x)
    case Float32 => RoundBinary(true, x) == Fin(x)
    case Float64 => RoundBinary(false, x) == Fin(x)
    case Float => true
    case Numeric => true
    case Decimal128 => IsDecimal128(x)
    case Instant => IsInteger(Nanos(x))
    case Duration => InRange(GoModel.Int64, Nanos(x))
  }

  // The number on the wire for value x.
  function WireValue(e: Enc, x: real): real {
    match e
    case Units(ns, _) => Per(Nanos(x), ns)
    case _ => x
  }

  // The value a wire number stands for.
  function FromWire(e: Enc, v: real): real {
    match e
    case Units(ns, _) => Seconds(Times(v, ns))
    case _ => v
  }

  // What Go must hold for value x: x itself, except that TypeSpec's float, which Go holds as a
  // float64, is rounded to it.
  ghost predicate Holds(s: Scalar, x: real, y: real) {
    if s.Float? then RoundBinary(false, x) == Fin(y) else y == x
  }

  // ------------------------------------------------------------------ texts

  // The number a JSON number text denotes (also the content of a string under @encode(string)).
  function Val(t: string): Option<real> { ParseDecimal(t) }

  // The text is within the range the runtime reads exactly (MaxExactDigits significant digits,
  // exponent within MaxExactExponent); larger texts are refused, never read approximately.
  ghost predicate {:axiom} ExactText(t: string)

  // ------------------------------------------------------------------ the Go side

  // The Go codec of a number on the wire.
  datatype Wire = WInt(k: GoModel.IntKind) | WFloat(f32: bool)

  // The Go representation of a scalar:
  //   Number(t, s)     a Go number of type t, with tsgo.IntCodec, Float64Codec, IntegerCodec or
  //                    DecimalCodec; s: tsgo.NumberAsString of its text codec
  //   InstantIn(k)     time.Time with tsgo.UnixTimestampCodec[k]
  //   DurationIn(u, w) tsgo.Duration with tsgo.DurationSecondsCodec (u = 10^9) or
  //                    DurationMillisecondsCodec (u = 10^6) of the number type w
  datatype Rep = Number(t: GoModel.GoType, asString: bool) | InstantIn(k: GoModel.IntKind) | DurationIn(unit: nat, w: Wire)

  ghost predicate InRange(k: GoModel.IntKind, v: real) {
    IsInteger(v) && GoModel.Lo(k) as real <= v <= GoModel.Hi(k) as real
  }

  // What decoding the number text t gives: the value Go holds, in the unit of the scalar; None:
  // an error. strconv.ParseFloat rounds to nearest and is refused when it overflows, or when a
  // nonzero number becomes zero.
  ghost function Decode(r: Rep, t: string): Option<real> {
    var v := Val(t);
    if v.None? then None
    else match r
      case Number(GoInt(k), _) => if ExactText(t) && InRange(k, v.value) then Some(v.value) else None
      case Number(GoFloat(f32), _) =>
        var y := RoundBinary(f32, v.value);
        if y.Fin? && (y.x == 0.0 ==> v.value == 0.0) then Some(y.x) else None
      case Number(GoBig(b), _) => if ExactText(t) && (b.Integer? ==> IsInteger(v.value)) then Some(v.value) else None
      case Number(_, _) => None
      case InstantIn(k) => if ExactText(t) && InRange(k, v.value) then Some(v.value) else None
      case DurationIn(u, WInt(k)) =>
        if ExactText(t) && InRange(k, v.value) && InRange(GoModel.Int64, Times(v.value, u)) then Some(Seconds(Times(v.value, u))) else None
      case DurationIn(u, WFloat(_)) =>
        if ExactText(t) && InRange(GoModel.Int64, Times(v.value, u)) then Some(Seconds(Times(v.value, u))) else None
  }

  // Encoding the held value y writes the number text t. Integers, tsgo.Integer and tsgo.Decimal
  // write their number; floats write a decimal that reads back as the same float (shortest
  // formatting); time.Time and tsgo.Duration fail unless the value is a whole number of the unit
  // in range, and a duration written as a float fails unless it reads back as itself.
  ghost predicate Writes(r: Rep, y: real, t: string) {
    var v := Val(t);
    v.Some? && ExactText(t)
    && match r
      case Number(GoInt(_), _) => v.value == y
      case Number(GoFloat(f32), _) => RoundBinary(f32, v.value) == Fin(y) && (v.value == 0.0 <==> y == 0.0)
      case Number(GoBig(_), _) => v.value == y
      case Number(_, _) => false
      case InstantIn(k) => InRange(k, y) && v.value == y
      case DurationIn(u, WInt(k)) => u > 0 && InRange(k, Per(Nanos(y), u)) && v.value == Per(Nanos(y), u)
      case DurationIn(u, WFloat(f32)) => Decode(r, t) == Some(y)
  }

  // A value of the Go type of the representation.
  ghost predicate GoHolds(r: Rep, y: real) {
    match r
    case Number(GoInt(k), _) => InRange(k, y)
    case Number(GoFloat(f32), _) => RoundBinary(f32, y) == Fin(y)
    case Number(GoBig(b), _) => b.Integer? ==> IsInteger(y)
    case Number(_, _) => false
    case InstantIn(_) => IsInteger(Nanos(y))
    case DurationIn(_, _) => InRange(GoModel.Int64, Nanos(y))
  }
}
