datatype Option<T> = None | Some(value: T)
datatype Read<T> = Absent | Value(v: T) | Error
datatype Kind = Single | Many
datatype Field = Field(name: string, kind: Kind, optional: bool)
datatype FieldVal = FAbsent | FOne(s: string) | FMany(xs: seq<string>)
type Pairs = seq<(string, string)>

function Pair(name: string, ss: seq<string>): Pairs { seq(|ss|, i requires 0 <= i < |ss| => (name, ss[i])) }

// The planted bug: an empty array writes nothing instead of being refused.
function GoWriteField(f: Field, v: FieldVal): Option<Pairs> {
  match v
  case FAbsent => if f.optional then Some([]) else None
  case FOne(s) => if f.kind == Single then Some([(f.name, s)]) else None
  case FMany(xs) => if f.kind == Many then Some(Pair(f.name, xs)) else None
}

function GoWrite(fs: seq<Field>, vs: seq<FieldVal>): Option<Pairs>
  requires |fs| == |vs|
{
  if |fs| == 0 then Some([])
  else
    var a := GoWriteField(fs[0], vs[0]);
    var b := GoWrite(fs[1..], vs[1..]);
    if a.Some? && b.Some? then Some(a.value + b.value) else None
}

function ValuesOf(ps: Pairs, name: string): seq<string> {
  if |ps| == 0 then [] else (if ps[0].0 == name then [ps[0].1] else []) + ValuesOf(ps[1..], name)
}

function GoReadField(f: Field, ps: Pairs): Read<FieldVal> {
  var ss := ValuesOf(ps, f.name);
  if |ss| == 0 then (if f.optional then Value(FAbsent) else Error)
  else if f.kind == Single then (if |ss| == 1 then Value(FOne(ss[0])) else Error)
  else Value(FMany(ss))
}

// False: fs = [Field("a", Many, true)], vs = [FMany([])], i = 0 reads back FAbsent.
lemma {:induction fs} R(fs: seq<Field>, vs: seq<FieldVal>, i: nat)
  requires |fs| == |vs| && i < |fs| && GoWrite(fs, vs).Some?
  requires forall a, b | 0 <= a < b < |fs| :: fs[a].name != fs[b].name
  ensures GoReadField(fs[i], GoWrite(fs, vs).value) == Value(vs[i])
{}

lemma Witness() ensures false {
  var fs, vs := [Field("a", Many, true)], [FMany([])];
  assert fs[1..] == [] && vs[1..] == [];
  var none: seq<string> := [];
  assert Pair("a", none) == [];
  assert GoWriteField(fs[0], vs[0]) == Some([]);
  assert GoWrite(fs[1..], vs[1..]) == Some([]);
  var a, b := GoWriteField(fs[0], vs[0]), GoWrite(fs[1..], vs[1..]);
  assert GoWrite(fs, vs) == Some(a.value + b.value);
  assert a.value + b.value == [];
  assert ValuesOf([], "a") == [];
  R(fs, vs, 0);
}
