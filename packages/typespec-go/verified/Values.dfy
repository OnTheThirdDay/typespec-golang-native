// The check generated for each numeric value (CheckOf) and the Go type of the members of closed
// enums and literal types (EnumBase), with the proofs: a Go value passes its check exactly when
// it is a value of its TypeSpec scalar, and Go holds every member exactly.
module Values {
  import opened Spec
  import GoModel
  import opened ScalarSpec
  import opened ValueSpec
  import Scalars

  // ------------------------------------------------------------------ the plans

  function CheckOf(s: Scalar, r: Rep): Check {
    if IsFloat(r) then Finite
    else match s
      case SafeInt => SafeRange
      case Decimal128 => Dec128
      case _ => NoCheck
  }

  predicate FitsInt(k: GoModel.IntKind, i: int) { GoModel.Lo(k) <= i <= GoModel.Hi(k) }

  // None: no Go type holds the members (they mix kinds, or the integers fit neither int64 nor
  // uint64, or a float64 would round an integer).
  function EnumBase(ls: seq<Lit>): Option<Base> {
    if forall l <- ls :: l.LString? then Some(BString)
    else if forall l <- ls :: l.LBool? then Some(BBool)
    else if forall l <- ls :: l.LInt? then
      if forall l <- ls :: FitsInt(GoModel.Int64, l.i) then Some(BInt(GoModel.Int64))
      else if forall l <- ls :: FitsInt(GoModel.Uint64, l.i) then Some(BInt(GoModel.Uint64))
      else None
    else if forall l <- ls :: l.LFloat? || (l.LInt? && -(Pow2(53) as int) <= l.i <= Pow2(53)) then Some(BFloat64)
    else None
  }

  // ------------------------------------------------------------------ numbers

  lemma Pow10Add(a: nat, b: nat)
    ensures Pow10(a + b) == Pow10(a) * Pow10(b)
  {
    if a > 0 { Pow10Add(a - 1, b); }
  }

  lemma ScalePos(q: int)
    ensures Scale(q) > 0.0
  {}

  // 10^a = 10^(a-m) · 10^m.
  lemma ScaleSplit(a: int, m: int)
    requires a >= m
    ensures Scale(a) == Pow10(a - m) as real * Scale(m)
  {
    var k := a - m;
    if m >= 0 {
      Pow10Add(k, m);
    } else if a >= 0 {
      Pow10Add(a, -m);
      var p, q := Pow10(a) as real, Pow10(-m) as real;
      assert Pow10(k) as real == p * q;
      calc {
        Pow10(k) as real * Scale(m);
        p * q * (1.0 / q);
        p;
      }
    } else {
      Pow10Add(k, -a);
      var p, q := Pow10(k) as real, Pow10(-a) as real;
      assert Pow10(-m) as real == p * q;
      calc {
        Pow10(k) as real * Scale(m);
        p * (1.0 / (p * q));
        1.0 / q;
      }
    }
  }

  // Two decimals are equal exactly when their coefficients are, scaled to the smaller exponent.
  lemma ScaleEq(a: int, s: int, b: int, q: int)
    requires a as real * Scale(s) == b as real * Scale(q)
    ensures s >= q ==> a * Pow10(s - q) == b
    ensures q >= s ==> b * Pow10(q - s) == a
  {
    var m := if s <= q then s else q;
    ScaleSplit(s, m);
    ScaleSplit(q, m);
    ScalePos(m);
    var x, y := a * Pow10(s - m), b * Pow10(q - m);
    assert x as real * Scale(m) == y as real * Scale(m);
    Cancel(x as real, y as real, Scale(m));
  }

  lemma Cancel(a: real, b: real, k: real)
    requires k > 0.0 && a * k == b * k
    ensures a == b
  {
    assert (a - b) * k == 0.0;
  }

  lemma DigitsBound(c: nat, k: nat)
    ensures Digits(c) <= k <==> c < Pow10(k)
  {
    if c > 0 && k > 0 { DigitsBound(c / 10, k - 1); }
  }

  lemma DigitsShift(c: nat, k: nat)
    requires c > 0
    ensures Digits(c * Pow10(k)) == Digits(c) + k
  {
    if k > 0 {
      DigitsShift(c, k - 1);
      var d := c * Pow10(k - 1);
      assert c * Pow10(k) == d * 10;
      assert (d * 10) / 10 == d;
    }
  }

  // Every positive number is its digits without trailing zeros, times a power of ten.
  lemma Strip(c: nat) returns (core: nat, v: nat)
    requires c > 0
    ensures core > 0 && core % 10 != 0 && c == core * Pow10(v)
    decreases c
  {
    if c % 10 != 0 { return c, 0; }
    core, v := Strip(c / 10);
    v := v + 1;
  }

  // A number without trailing zeros is not a larger power of ten times another number.
  lemma NoTen(core: nat, k: nat, b: int)
    requires core % 10 != 0 && core == b * Pow10(k)
    ensures k == 0
  {
    if k > 0 {
      assert core == (b * Pow10(k - 1)) * 10;
    }
  }

  // The digits of a decimal are unique: parseDecimalParts finds the only ones.
  lemma PartsUnique(x: real, c1: nat, n1: nat, e1: int, c2: nat, n2: nat, e2: int)
    requires Parts(x, c1, n1, e1) && Parts(x, c2, n2, e2)
    ensures n1 == n2 && c1 == c2 && (c1 > 0 ==> e1 == e2)
  {
    if c1 == 0 || c2 == 0 {
      ScalePos(e1 - n1);
      ScalePos(e2 - n2);
      return;
    }
    var s1, s2 := e1 - n1, e2 - n2;
    ScaleEq(c1, s1, c2, s2);
    if s1 >= s2 { NoTen(c2, s1 - s2, c1); } else { NoTen(c1, s2 - s1, c2); }
  }

  // The digit test of tsgo.Decimal128 decides IEEE 754 decimal128.
  lemma Decimal128Exact(x: real, c: nat, n: nat, exp: int)
    requires Parts(x, c, n, exp)
    ensures Dec128Accepts(n, exp) <==> IsDecimal128(x)
  {
    if Dec128Accepts(n, exp) { Dec128Sound(x, c, n, exp); }
    if IsDecimal128(x) {
      var c', q :| -(Pow10(34) as int) < c' < Pow10(34) && -6176 <= q <= 6111 && x == DecimalValue(c', q);
      Dec128Complete(x, c, n, exp, c', q);
    }
  }

  lemma {:isolate_assertions} Dec128Sound(x: real, c: nat, n: nat, exp: int)
    requires Parts(x, c, n, exp) && Dec128Accepts(n, exp)
    ensures IsDecimal128(x)
  {
    if c == 0 {
      assert x == DecimalValue(0, 0);
      return;
    }
    var q := if exp - 34 > -6176 then exp - 34 else -6176;
    var k: nat := exp - n - q;
    var coeff := c * Pow10(k);
    DigitsShift(c, k);
    DigitsBound(coeff, 34);
    assert coeff < Pow10(34);
    var s := exp - n;
    assert Abs(x) == c as real * Scale(s);
    Rescale(c, s, q);
    assert s - q == k;
    var signed := Signed(x, coeff, q);
    assert -(Pow10(34) as int) < signed < Pow10(34) && -6176 <= q <= 6111;
  }

  // A number is its magnitude with its sign.
  lemma Signed(x: real, a: nat, q: int) returns (c: int)
    requires Abs(x) == a as real * Scale(q)
    ensures x == DecimalValue(c, q) && (c == a || c == -(a as int))
  {
    c := if x < 0.0 then -(a as int) else a;
  }

  // c × 10^s = (c × 10^(s-q)) × 10^q.
  lemma Rescale(c: nat, s: int, q: int)
    requires s >= q
    ensures c as real * Scale(s) == (c * Pow10(s - q)) as real * Scale(q)
  {
    ScaleSplit(s, q);
    var p := Pow10(s - q) as real;
    calc {
      c as real * Scale(s);
      c as real * (p * Scale(q));
      (c as real * p) * Scale(q);
      (c * Pow10(s - q)) as real * Scale(q);
    }
  }

  lemma Dec128Complete(x: real, c: nat, n: nat, exp: int, c': int, q: int)
    requires Parts(x, c, n, exp)
    requires -(Pow10(34) as int) < c' < Pow10(34) && -6176 <= q <= 6111 && x == DecimalValue(c', q)
    ensures Dec128Accepts(n, exp)
  {
    if c == 0 { return; }
    var a: nat := if c' < 0 then -c' else c';
    ScalePos(q);
    assert a > 0;
    assert c as real * Scale(exp - n) == a as real * Scale(q);
    ScaleEq(c, exp - n, a, q);
    if exp - n < q {
      NoTen(c, q - (exp - n), a);
    }
    var k: nat := exp - n - q;
    assert a == c * Pow10(k);
    DigitsShift(c, k);
    DigitsBound(a, 34);
  }

  lemma Pow2Add(a: nat, b: nat)
    ensures Pow2(a + b) == Pow2(a) * Pow2(b)
  {
    if a > 0 { Pow2Add(a - 1, b); }
  }

  lemma MaxSafeIs()
    ensures Pow2(53) - 1 == MaxSafe
  {
    assert Pow2(10) == 1024;
    Pow2Add(10, 10); Pow2Add(20, 10); Pow2Add(30, 10); Pow2Add(40, 10); Pow2Add(50, 3);
    assert Pow2(3) == 8;
  }

  // ------------------------------------------------------------------ the theorems

  // A Go value passes the check generated for its scalar exactly when it is a value of the
  // scalar: NaN and infinities are refused, safeint is held to ±(2^53 - 1), and a decimal128
  // value must fit 34 digits and the exponent range. Every other Go value of the planned type is
  // already a value of the scalar.
  lemma ChecksExact(s: Scalar, e: Enc, bounded: bool, g: GoNum)
    requires Scalars.Plan(s, e, bounded).Some?
    requires GoValue(Scalars.Plan(s, e, bounded).value, g)
    ensures Accepts(CheckOf(s, Scalars.Plan(s, e, bounded).value), g) <==> g.Num? && Domain(s, g.y)
  {
    var r := Scalars.Plan(s, e, bounded).value;
    if g.Num? {
      match s
      case SafeInt =>
        MaxSafeIs();
      case Decimal128 =>
        if Accepts(Dec128, g) {
          var c: nat, n: nat, exp: int :| Parts(g.y, c, n, exp) && Dec128Accepts(n, exp);
          Decimal128Exact(g.y, c, n, exp);
        }
        if IsDecimal128(g.y) {
          var c, q :| -(Pow10(34) as int) < c < Pow10(34) && -6176 <= q <= 6111 && g.y == DecimalValue(c, q);
          var p := PartsOf(g.y, c, q);
          Decimal128Exact(g.y, p.0, p.1, p.2);
        }
      case _ =>
    }
  }

  // Every decimal has digits.
  lemma PartsOf(x: real, c: int, q: int) returns (p: (nat, nat, int))
    requires x == c as real * Scale(q)
    ensures Parts(x, p.0, p.1, p.2)
  {
    if c == 0 { return (0, 0, 0); }
    var a: nat := if c < 0 then -c else c;
    var core, v := Strip(a);
    var n := Digits(core);
    ScaleSplit(q + v, q);
    assert Abs(x) == a as real * Scale(q);
    p := (core, n, q + v + n);
  }

  // Go holds every member of an enum or literal type exactly in its Go type: the constants of
  // tsgo.OneOf are the members, neither rounded nor refused by the Go compiler.
  lemma EnumExact(ls: seq<Lit>)
    requires EnumBase(ls).Some? && forall l <- ls :: Float64Lit(l)
    ensures forall l <- ls :: HeldExactly(EnumBase(ls).value, l)
  {
    var b := EnumBase(ls).value;
    forall l <- ls ensures HeldExactly(b, l) {
      if b == BFloat64 && l.LInt? { RoundInteger(false, l.i); }
    }
  }

  // Members of one kind get a Go type: strings, booleans, and integers that all fit int64 or
  // all fit uint64.
  lemma EnumTotal(ls: seq<Lit>)
    requires (forall l <- ls :: l.LString?) || (forall l <- ls :: l.LBool?)
             || (forall l <- ls :: l.LInt? && FitsInt(GoModel.Int64, l.i))
             || (forall l <- ls :: l.LInt? && FitsInt(GoModel.Uint64, l.i))
    ensures EnumBase(ls).Some?
  {}
}
