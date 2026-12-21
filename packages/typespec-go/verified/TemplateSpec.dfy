// How http.ServeMux sees the path of a request, for the routes of URI templates.
//
// Trusted: a model of net/http. ServeMux matches the segments of the escaped path, each one
// unescaped; a request with an invalid escape never reaches it. A segment that unescapes to a
// single slash ("%2F") is what ServeMux's matcher uses for a trailing slash: it matches {$} and
// {x...}, never {x} (routingNode.matchPath), so the generated server answers 404 for such a path
// before any operation (tsgo.Routable). test/templates.test.ts and runtime/routes_test.go send
// such paths to ServeMux.
module TemplateSpec {
  import opened Spec
  import RouteSpec
  import UriSpec

  // A segment as ServeMux matches it: a single slash is an empty segment (a trailing slash).
  function MuxSegment(s: string): string { if s == "/" then "" else s }

  function MuxSegments(ss: seq<string>): seq<string> { seq(|ss|, i requires 0 <= i < |ss| => MuxSegment(ss[i])) }

  // The segments ServeMux matches a pattern against: the escaped path after its leading slash,
  // split at '/', each unescaped. None: no leading slash, or an invalid escape.
  function MuxPath(raw: string): Option<RouteSpec.Path> {
    if |raw| == 0 || raw[0] != '/' then None
    else
      var d := UriSpec.DecAll(UriSpec.Split(raw[1..], '/'));
      if d.None? then None else Some(MuxSegments(d.value))
  }

  // ------------------------------------------------------------------ the paths of a template

  // A variable as routing sees it: its values can have any characters and be empty. Their type,
  // and whether a required value is there, are checked once the operation runs.
  function Loose(v: UriSpec.Var): UriSpec.Var { v.(chars := None, optional := true) }

  function LooseAll(es: seq<UriSpec.Elem>): seq<UriSpec.Elem> {
    if |es| == 0 then [] else [if es[0].Hole? then UriSpec.Hole(Loose(es[0].v)) else es[0]] + LooseAll(es[1..])
  }

  // The variables with a prefix modifier ({x:3}; prefixed counts the variables in order) hold
  // their shortest prefix, of one character: a route that takes every path of these values takes
  // every path of longer prefixes too.
  predicate Prefixed(xs: seq<Option<UriSpec.Value>>, prefixed: set<nat>) {
    forall j | j in prefixed && j < |xs| && xs[j].Some? :: Short(xs[j].value)
  }

  predicate Short(x: UriSpec.Value) {
    match x
    case Scalar(s) => |s| <= 1
    case Many(items) => forall s <- items :: |s| <= 1
    case Pairs(ps) => forall p <- ps :: |p.1| <= 1
  }

  // The segment where a final {+x} starts, or the length of the template.
  function RestStart(t: RouteSpec.Template): nat {
    if |t| == 0 || t[0].TRest? then 0 else 1 + RestStart(t[1..])
  }

  // A path as ServeMux sees it (bytes, at least one segment, none a single slash) whose segments
  // from a final {+x} on are text {+x} can write: no '?', '#', escape or slash. ServeMux gives any
  // other text to a {x...} too: there the generated server is lenient.
  predicate Writable(t: RouteSpec.Template, path: RouteSpec.Path) {
    && |path| > 0
    && (forall s <- path :: UriSpec.Bytes(s) && s != "/")
    && forall k | RestStart(t) <= k < |path| :: UriSpec.Carries(UriSpec.Reserved, path[k]) && '/' !in path[k]
  }

  // No segment of the path is a single escaped slash: ServeMux sees every segment as it is.
  predicate NoSlashSegment(raw: string) {
    |raw| > 0 && raw[0] == '/'
    && forall s <- UriSpec.Split(raw[1..], '/') :: UriSpec.Dec(s) != Some("/")
  }
}
