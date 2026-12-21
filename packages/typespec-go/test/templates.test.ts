/**
 * The boundary of the verified segments of URI templates (verified/TemplateSpec.dfy,
 * verified/Templates.dfy).
 *
 * That the test of a route accepts only paths its ServeMux pattern matches is proven relative to
 * the model of the regular expression (UriSpec.Reads) and of how ServeMux sees a path
 * (TemplateSpec.MuxPath). This test builds random paths for templates whose expressions share
 * segments with text, and checks with net/http that every path the regular expression of an
 * operation accepts reaches that operation.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { generateGoPackage, runGo } from "../src/testing/index.js";

const OPS: { route: string; params: string }[] = [
  { route: "/files/{name}.json", params: "@path name: string" },
  { route: "/a{/b*}/c", params: "@path b?: string[]" },
  { route: "/x/{+rest}/end", params: "@path rest: string" },
  { route: "/p/{a}/q{;m}", params: "@path a: string, @path m?: string" },
  { route: "/s/{a}/n{.b}", params: "@path a: string, @path b?: string" },
  { route: "/t/{a}/{b}.txt", params: "@path a: string, @path b: string" },
];

let seed = 11;
const rand = (n: number) => {
  seed = (seed * 1103515245 + 12345) % 2147483648;
  return Math.floor(seed / 65536) % n; // the high bits: the low bits of this generator cycle
};
const PIECES = ["a", "b", "/", "%2F", "%41", ".", ";", "=", "%C3%A9", ",", "m", "json", "txt", ""];
const filler = () => Array.from({ length: rand(4) }, () => PIECES[rand(PIECES.length)]).join("");

const paths: string[][] = OPS.map(({ route }) => {
  const out = new Set<string>();
  for (let i = 0; i < 400; i++) out.add(route.replace(/\{[^}]*\}/g, filler));
  // Paths of the other routes, and some that are almost right.
  for (let i = 0; i < 50; i++) out.add(OPS[rand(OPS.length)].route.replace(/\{[^}]*\}/g, filler));
  return [...out];
});

const GO = `package gen

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"net/url"
	"regexp"
	"strings"
	"testing"
)

// slashSegment: a segment of the escaped path unescapes to a single slash, which ServeMux reads
// as a trailing slash (TemplateSpec.MuxSegment). The generated server answers 404 (tsgo.Routable).
func slashSegment(p string) bool {
	for _, s := range strings.Split(strings.TrimPrefix(p, "/"), "/") {
		if u, err := url.PathUnescape(s); err == nil && u == "/" {
			return true
		}
	}
	return false
}

// muxModel checks TemplateSpec.MuxSegment on ServeMux itself.
func muxModel() []string {
	mux := http.NewServeMux()
	for _, p := range []string{"GET /q/{a}", "GET /x/{$}", "GET /w/{rest...}"} {
		mux.HandleFunc(p, func(http.ResponseWriter, *http.Request) {})
	}
	var bad []string
	for u, want := range map[string]int{"/q/%2F": 404, "/q/%2f": 404, "/q/a%2Fb": 200, "/x/%2F": 200, "/w/%2F": 200} {
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, httptest.NewRequest("GET", "http://x"+u, nil))
		if rec.Code != want {
			bad = append(bad, u+": "+http.StatusText(rec.Code))
		}
	}
	return bad
}

type app struct{ called *int }

APP

func TestTemplates(t *testing.T) {
	data, _ := os.ReadFile("input.json")
	var paths [][]string
	if err := json.Unmarshal(data, &paths); err != nil {
		t.Fatal(err)
	}
	routes := []*regexp.Regexp{ROUTES}
	called := -1
	h := NewHandler(app{&called}, ServerOptions{})
	problems := muxModel()
	checked, refused := 0, 0
	for i, ps := range paths {
		for _, p := range ps {
			if slashSegment(p) {
				called = -1
				rec := httptest.NewRecorder()
				h.ServeHTTP(rec, httptest.NewRequest("GET", "http://x"+p, nil))
				cleaned := rec.Code == http.StatusMovedPermanently || rec.Code == http.StatusTemporaryRedirect || rec.Code == http.StatusPermanentRedirect
				if !cleaned && rec.Code != http.StatusNotFound || called != -1 {
					problems = append(problems, p+": a segment is an escaped slash, but answered with "+http.StatusText(rec.Code))
				}
				refused++
				continue
			}
			if !routes[i].MatchString(p) {
				continue
			}
			called = -1
			r := httptest.NewRequest("GET", "http://x"+p, nil)
			rec := httptest.NewRecorder()
			h.ServeHTTP(rec, r)
			switch {
			case rec.Code == http.StatusMovedPermanently || rec.Code == http.StatusTemporaryRedirect || rec.Code == http.StatusPermanentRedirect:
				// ServeMux cleans the path first: outside the theorem.
			case rec.Code == http.StatusBadRequest && called == -1:
				// Reached the operation, which refused a parameter.
				checked++
			case called != i:
				problems = append(problems, p+": accepted by the route of operation "+string(rune('0'+i))+" but answered with "+http.StatusText(rec.Code))
			default:
				checked++
			}
		}
	}
	b, _ := json.Marshal(map[string]any{"problems": problems, "checked": checked, "refused": refused})
	os.WriteFile("output.json", b, 0o644)
}
`;

describe("URI templates: the test of a route accepts only what its pattern matches", () => {
  it("every path the regular expression of an operation accepts reaches it", async () => {
    const tsp = [`import "@typespec/http";`, `using Http;`, `@service namespace S;`, ...OPS.map((o, i) => `@route("${o.route}") @get op f${i}(${o.params}): void;`)].join("\n");
    const { diagnostics, dir } = await generateGoPackage(tsp, "templates");
    expect(diagnostics.filter((d) => d.severity === "error").map((d) => d.message)).toEqual([]);
    const server = readFileSync(join(dir, "server.go"), "utf8");
    const app = OPS.map((_, i) => `func (a app) F${i}(_ context.Context, _ F${i}RequestObject) (F${i}ResponseObject, error) {\n\t*a.called = ${i}\n\treturn F${i}204Response{}, nil\n}`).join("\n\n");
    // Every operation of OPS has a regular expression: its template is not plain.
    for (let i = 0; i < OPS.length; i++) expect(server).toContain(`routeF${i} = regexp.MustCompile`);
    writeFileSync(join(dir, "input.json"), JSON.stringify(paths));
    writeFileSync(join(dir, "templates_test.go"), GO.replace("APP", app).replace("ROUTES", OPS.map((_, i) => `routeF${i}`).join(", ")));
    const r = runGo(dir, ["test", "-count=1", "."]);
    expect(r.output).toMatch(/^ok/m);
    const out = JSON.parse(readFileSync(join(dir, "output.json"), "utf8"));
    expect(out.problems ?? []).toEqual([]);
    expect(out.checked).toBeGreaterThan(500);
    expect(out.refused).toBeGreaterThan(30);
  }, 600_000);
});
