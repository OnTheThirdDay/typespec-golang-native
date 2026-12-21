// The checks of generated code, from the text of the declared patterns to the reports of whole
// values.
//
// Lower.LowerCorrect and Validate.ValidationCorrect assume that the regular expressions of
// generated code match what the declared patterns match (GoModel.RegexFaithful). Here the
// regular expression is the one in the generated code: the printed text of the translation
// (RegexText.Print), as Go's regexp/syntax reads it (RegexTextSpec.GoReads). The theorems below
// prove the assumption for it, so they hold with no assumption about patterns.
//
// Trusted: the parser of patterns (parse: src/regex.ts, with @eslint-community/regexpp), and the
// models the theorems they join use.
module Checks {
  import Spec
  import GoModel
  import opened RegexSpec
  import Regex
  import RegexText
  import RegexTextSpec
  import Lower
  import Validate
  import ValidateSpec

  // What the regular expression of generated code matches: Go reads the printed text of the
  // translation of the pattern. The emitter refuses a pattern that has no translation and
  // generates no code with it, so that case is the declared pattern itself.
  ghost function Printed(parse: string -> Ecma): GoModel.GoMatcher {
    (p: string, b: seq<GoModel.byte>) =>
      var s := GoModel.Utf8Decode(b);
      match Regex.Translate(parse(p))
      case Ok(re) =>
        var g := RegexTextSpec.GoReads(RegexText.Print(re));
        g.Some? && GoTest(g.value, s)
      case Rejected(_) => EcmaTest(parse(p), s)
  }

  // The text in generated code matches exactly what the declared pattern matches.
  lemma PrintedFaithful(parse: string -> Ecma)
    ensures GoModel.RegexFaithful(Printed(parse), Regex.Declared(parse))
  {
    forall p: string, b: seq<GoModel.byte>
      ensures Printed(parse)(p, b) == Regex.Declared(parse)(p, GoModel.Utf8Decode(b))
    {
      if Regex.Translate(parse(p)).Ok? {
        RegexText.TranslatedText(parse(p), GoModel.Utf8Decode(b));
      }
    }
  }

  // The checks of one value report exactly Spec.SpecReports for its JSON value, with the
  // patterns as declared.
  lemma LowerFromText(t: GoModel.GoType, c: Spec.Constraints, g: GoModel.GoValue, v: Spec.Value, parse: string -> Ecma)
    requires Lower.Lower(t, c).Ok? && GoModel.WellTyped(t, g) && GoModel.Encodes(t, g, v)
    ensures GoModel.ReportsAll(Lower.Lower(t, c).value, g, Printed(parse))
            == Spec.SpecReports(GoModel.PrecisionOf(t), c, v, Regex.Declared(parse))
  {
    PrintedFaithful(parse);
    Lower.LowerCorrect(t, c, g, v, Printed(parse), Regex.Declared(parse));
  }

  // For a value decoded from JSON, the JSON that was sent has the same violations as the JSON Go
  // writes for the value: checking JsonOf checks what the client sent.
  lemma SentReports(t: GoModel.GoType, c: Spec.Constraints, sent: Spec.Value, g: GoModel.GoValue, parse: string -> Ecma)
    requires Lower.Lower(t, c).Ok? && GoModel.Decodes(t, sent, g)
    ensures Spec.SpecReports(GoModel.PrecisionOf(t), c, sent, Regex.Declared(parse))
            == Spec.SpecReports(GoModel.PrecisionOf(t), c, GoModel.JsonOf(g), Regex.Declared(parse))
  {
    PrintedFaithful(parse);
    GoModel.DecodedIsEncoded(t, sent, g);
    GoModel.JsonOfEncodes(t, g);
    Lower.LowerCorrect(t, c, g, sent, Printed(parse), Regex.Declared(parse));
    Lower.LowerCorrect(t, c, g, GoModel.JsonOf(g), Printed(parse), Regex.Declared(parse));
  }

  // Every generated ValidateWith method reports exactly the violations of its value, at every
  // depth, with the patterns as declared.
  lemma ValidationFromText(sites: seq<ValidateSpec.Site>, ds: seq<ValidateSpec.Decl>, view: (nat, ValidateSpec.Val) -> GoModel.GoValue,
                           json: (nat, ValidateSpec.Val) -> Spec.Value, parse: string -> Ecma, open: ValidateSpec.Checks,
                           d: nat, v: ValidateSpec.Val, path: ValidateSpec.Path)
    requires d < |ds|
    requires Validate.Lowered(sites) && Validate.SameValues(sites, view, json)
    ensures var ms := Validate.GenMethods(Validate.Needed(sites, ds), ds);
      ValidateSpec.RunMethod(ms, Validate.Generated(sites, view, Printed(parse), open), ms[d], v, path)
      == ValidateSpec.DeclFindings(ds, ValidateSpec.Declared(sites, json, Regex.Declared(parse), open), ds[d], v, path)
  {
    PrintedFaithful(parse);
    Validate.ValidationCorrect(sites, ds, view, json, Printed(parse), Regex.Declared(parse), open, d, v, path);
  }
}
