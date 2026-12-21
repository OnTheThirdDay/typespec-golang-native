// The axioms of the proofs do not contradict each other.
//
// Spec.dfy leaves IEEE rounding abstract (RoundBinary) and states four facts about it as axioms.
// If those facts contradicted each other, every theorem would hold for a false reason. Here a
// function that satisfies all four is written out, so the facts have a model and cannot
// contradict each other. (It does not round, so it is not IEEE rounding: that the facts hold of
// float32 and float64 is checked against Go by runtime/gomodel_test.go.)
//
// The only other axiom, ScalarSpec.ExactText, is a predicate with no stated facts, so it
// cannot contradict anything.
module Consistency {
  import opened Spec

  // Keeps the number, and gives an infinity from the overflow threshold on.
  ghost function Keep(binary32: bool, r: real): Ext {
    if r >= Overflow(binary32) then PosInf
    else if r <= -Overflow(binary32) then NegInf
    else Fin(r)
  }

  // Spec.RoundMonotone holds of Keep.
  lemma KeepMonotone(binary32: bool, a: real, b: real)
    requires a <= b
    ensures ExtLe(Keep(binary32, a), Keep(binary32, b))
  {}

  // Spec.RoundOverflow holds of Keep.
  lemma KeepOverflow(binary32: bool, r: real)
    ensures Keep(binary32, r).PosInf? <==> r >= Overflow(binary32)
    ensures Keep(binary32, r).NegInf? <==> r <= -Overflow(binary32)
  {}

  lemma Pow2Mono(a: nat, b: nat)
    requires a <= b
    ensures Pow2(a) <= Pow2(b)
    decreases b
  {
    if a < b {
      Pow2Mono(a, b - 1);
    }
  }

  // Both formats hold their largest exact integer below the overflow threshold.
  lemma BelowOverflow(binary32: bool)
    ensures (Pow2(if binary32 then 24 else 53) as real) < Overflow(binary32)
  {
    reveal Overflow();
    if binary32 {
      Pow2Mono(24, 103);
      assert Pow2(25) - 1 >= 2 by { Pow2Mono(2, 25); }
    } else {
      Pow2Mono(53, 970);
      assert Pow2(54) - 1 >= 2 by { Pow2Mono(2, 54); }
    }
  }

  // Spec.RoundInteger holds of Keep.
  lemma KeepInteger(binary32: bool, i: int)
    requires -(Pow2(if binary32 then 24 else 53) as int) <= i <= Pow2(if binary32 then 24 else 53)
    ensures Keep(binary32, i as real) == Fin(i as real)
  {
    BelowOverflow(binary32);
  }

  // Spec.RoundIdempotent holds of Keep.
  lemma KeepIdempotent(binary32: bool, r: real)
    requires Keep(binary32, r).Fin?
    ensures Keep(binary32, Keep(binary32, r).x) == Keep(binary32, r)
  {}
}
