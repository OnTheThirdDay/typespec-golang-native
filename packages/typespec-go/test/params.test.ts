/**
 * The boundary of the verified readers and writers of headers, cookies and form bodies
 * (verified/ParamSpec.dfy, verified/Params.dfy).
 *
 * The theorems hold relative to a model of runtime/server.go, of the form statements the emitter
 * prints, and of what net/http does to a received field line. This test runs the Go code on
 * random lines and items built from commas, spaces, tabs and other characters, and compares it
 * with the meaning RFC 9110 gives (computed here as ParamSpec does), over real HTTP connections
 * as well as directly. It also round-trips form bodies through a generated handler.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { generateGoPackage, runGo } from "../src/testing/index.js";

// ------------------------------------------------------------------------------------ the spec

const ows = (c: string) => c === " " || c === "\t";
function trim(s: string): string {
  let a = 0;
  let b = s.length;
  while (a < b && ows(s[a])) a++;
  while (b > a && ows(s[b - 1])) b--;
  return s.slice(a, b);
}
const fieldValue = (s: string) => [...s].every((c) => c === "\t" || (c >= " " && c !== "\x7f"));
/** ParamSpec.Elements and ListMeaning. */
const elements = (v: string) => v.split(",").map(trim).filter((e) => e !== "");
const listMeaning = (lines: string[]) => elements(lines.join(", "));
/** ParamSpec.GoSendArray and GoSendValue. */
const carried = (s: string) => s !== "" && !s.includes(",") && trim(s) === s && fieldValue(s);
const sendArray = (xs: string[]) => (xs.every(carried) ? xs.join(",") : undefined);
const sendValue = (s: string) => (fieldValue(s) && trim(s) === s ? s : undefined);
const cookieOctet = (c: string) => c === "!" || (c >= "#" && c <= "+") || (c >= "-" && c <= ":") || (c >= "<" && c <= "[") || (c >= "]" && c <= "~");

// ------------------------------------------------------------------------------------ the cases

let seed = 7;
const rand = (n: number) => {
  seed = (seed * 1103515245 + 12345) % 2147483648;
  return Math.floor(seed / 65536) % n; // the high bits: the low bits of this generator cycle
};
const ALPHABET = ["a", "b", "1", ",", " ", "\t", "é", "\u00a0", '"', ";", "="];
const text = (max: number) => Array.from({ length: rand(max + 1) }, () => ALPHABET[rand(ALPHABET.length)]).join("");
const COOKIE = ["a", "Z", "0", "!", "#", "-", ".", ":", "<", "[", "]", "~", "%", "+"];

const LINES: string[][] = [[], [""], ["a"], ["a", ""], ["", "a"], ["a,", "b"], [" a , b "], ["a,,b"], ["\ta\t"], ["\u00a0"], [",", ","], ["a, b", "c"]];
for (let i = 0; i < 300; i++) LINES.push(Array.from({ length: 1 + rand(3) }, () => text(8)));
const ITEMS: string[][] = [[], [""], ["a", ""], ["a"], ["a b"], [" a"], ["a "], ["a,b"], ["\u00a0"], ["é", "b"]];
for (let i = 0; i < 300; i++) ITEMS.push(Array.from({ length: rand(4) }, () => text(4)));
const VALUES = ["", "a", " a", "a ", "a\t", "a, b", "\u00a0x", "é"];
for (let i = 0; i < 100; i++) VALUES.push(text(6));
const COOKIES: string[][] = [["a"], ["a", "b"], ["", "a"], ["a", ""]];
for (let i = 0; i < 100; i++) COOKIES.push(Array.from({ length: 1 + rand(3) }, () => Array.from({ length: rand(4) }, () => COOKIE[rand(COOKIE.length)]).join("")));

// ------------------------------------------------------------------------------------------ Go

const SPEC = `import "@typespec/http";
using Http;
@service namespace S;
model F { tags: string[]; extra?: string[]; name: string; }
@route("/form") @post
op form(@header contentType: "application/x-www-form-urlencoded", @body body: F): { @header contentType: "application/x-www-form-urlencoded"; @body body: F };
`;

const GO = `package gen

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"testing"

	"example.com/gen/tsgo"
)

type input struct {
	Lines   [][]string
	Items   [][]string
	Values  []string
	Cookies [][]string
}

type arrayOut struct {
	Direct, Combined, Wire []string
	Err                    string
}

type sendOut struct {
	Text, Err string
	Back      []string
}

type valueOut struct {
	Err, Back string
}

type formOut struct {
	Status int
	Body   string
}

// received sends the lines of header X over a real connection and returns what the handler reads.
func received(srv *httptest.Server, lines []string, header string) ([]string, string) {
	conn, err := net.Dial("tcp", srv.Listener.Addr().String())
	if err != nil {
		return nil, err.Error()
	}
	defer conn.Close()
	var b strings.Builder
	b.WriteString("GET / HTTP/1.1\\r\\nHost: x\\r\\n")
	for _, l := range lines {
		b.WriteString(header + ": " + l + "\\r\\n")
	}
	b.WriteString("Connection: close\\r\\n\\r\\n")
	conn.Write([]byte(b.String()))
	resp, err := http.ReadResponse(bufio.NewReader(conn), nil)
	if err != nil {
		return nil, err.Error()
	}
	defer resp.Body.Close()
	var out []string
	if err := json.NewDecoder(resp.Body).Decode(&out); err != nil {
		return nil, "decode: " + err.Error()
	}
	return out, ""
}

type app struct{}

func (app) Form(_ context.Context, r FormRequestObject) (FormResponseObject, error) {
	return Form200FormResponse{Body: r.Body}, nil
}

func TestParams(t *testing.T) {
	data, _ := os.ReadFile("input.json")
	var in input
	if err := json.Unmarshal(data, &in); err != nil {
		t.Fatal(err)
	}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var xs []string
		var err error
		if _, ok := r.Header["X"]; ok {
			xs, _, err = tsgo.DecodeHeaderArray(r.Header, "X", tsgo.StringText)
		} else if _, ok := r.Header["Y"]; ok {
			var v string
			v, _, err = tsgo.DecodeHeaderValue(r.Header, "Y", tsgo.StringText)
			xs = []string{v}
		}
		if err != nil {
			xs = []string{"error: " + err.Error()}
		}
		json.NewEncoder(w).Encode(xs)
	}))
	defer srv.Close()

	out := map[string]any{}
	var arrays []arrayOut
	for _, lines := range in.Lines {
		var o arrayOut
		h := http.Header{"X": lines}
		o.Direct, _, _ = tsgo.DecodeHeaderArray(h, "X", tsgo.StringText)
		if len(lines) > 0 {
			o.Combined, _, _ = tsgo.DecodeHeaderArray(http.Header{"X": {strings.Join(lines, ", ")}}, "X", tsgo.StringText)
		}
		if len(lines) > 0 {
			o.Wire, o.Err = received(srv, lines, "X")
		}
		arrays = append(arrays, o)
	}
	out["arrays"] = arrays

	var sends []sendOut
	for _, xs := range in.Items {
		var o sendOut
		s, err := tsgo.FormatHeaderArray(xs, tsgo.StringText)
		if err == nil {
			err = tsgo.SetResponseHeader(http.Header{}, "X", s)
		}
		if err != nil {
			o.Err = err.Error()
		} else {
			o.Text = s
			o.Back, o.Err = received(srv, []string{s}, "X")
		}
		sends = append(sends, o)
	}
	out["sends"] = sends

	var values []valueOut
	for _, s := range in.Values {
		var o valueOut
		if err := tsgo.SetResponseHeader(http.Header{}, "Y", s); err != nil {
			o.Err = err.Error()
		} else {
			back, e := received(srv, []string{s}, "Y")
			if e != "" || len(back) != 1 {
				o.Err = fmt.Sprintf("received %q %s", back, e)
			} else {
				o.Back = back[0]
			}
		}
		values = append(values, o)
	}
	out["values"] = values

	var cookies [][]string
	for _, xs := range in.Cookies {
		r := httptest.NewRequest("GET", "/", nil)
		r.Header.Set("Cookie", "other=1; c="+strings.Join(xs, ",")+"; last=2")
		got, _, err := tsgo.DecodeCookieArray(r, "c", tsgo.StringText)
		if err != nil {
			got = []string{"error: " + err.Error()}
		}
		cookies = append(cookies, got)
	}
	out["cookies"] = cookies

	// Form bodies through the generated handler: what it writes is what it read.
	var forms []formOut
	opts := ServerOptions{}
	h := NewHandler(app{}, opts)
	for _, body := range []string{
		url.Values{"tags": {"a", "b"}, "name": {"n"}}.Encode(),
		url.Values{"tags": {""}, "name": {""}, "extra": {"x"}}.Encode(),
		url.Values{"name": {"n"}}.Encode(),
		url.Values{"tags": {"a"}, "name": {"n", "m"}}.Encode(),
	} {
		r := httptest.NewRequest("POST", "/form", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, r)
		forms = append(forms, formOut{rec.Code, rec.Body.String()})
	}
	out["forms"] = forms

	// The writer refuses an empty array: no pair would carry it.
	var refused []string
	for _, f := range []F{{Tags: []string{}, Name: "n"}, {Tags: []string{"a"}, Extra: &[]string{}, Name: "n"}, {Tags: []string{"a"}, Name: "n"}} {
		rec := httptest.NewRecorder()
		err := Form200FormResponse{Body: f}.VisitFormResponse(rec)
		if err != nil {
			refused = append(refused, err.Error())
		} else {
			refused = append(refused, "")
		}
	}
	out["refused"] = refused

	b, _ := json.Marshal(out)
	os.WriteFile("output.json", b, 0o644)
}
`;

describe("headers, cookies and form bodies: the boundary of the verified readers", () => {
  it("reads and writes as ParamSpec says, over real connections too", async () => {
    const { diagnostics, dir } = await generateGoPackage(SPEC, "params");
    expect(diagnostics.filter((d) => d.severity === "error").map((d) => d.message)).toEqual([]);
    writeFileSync(join(dir, "input.json"), JSON.stringify({ Lines: LINES, Items: ITEMS, Values: VALUES, Cookies: COOKIES }));
    writeFileSync(join(dir, "params_test.go"), GO);
    const r = runGo(dir, ["test", "-count=1", "."]);
    expect(r.output).toMatch(/^ok/m);
    const out = JSON.parse(readFileSync(join(dir, "output.json"), "utf8"));
    const problems: string[] = [];
    const same = (a: string[] | null, b: string[]) => JSON.stringify(a ?? []) === JSON.stringify(b);
    const show = (x: unknown) => JSON.stringify(x);

    LINES.forEach((lines, i) => {
      const o = out.arrays[i];
      const want = listMeaning(lines);
      if (!same(o.Direct, want)) problems.push(`lines ${show(lines)}: read ${show(o.Direct)}, RFC 9110 means ${show(want)}`);
      if (lines.length && !same(o.Combined, want)) problems.push(`lines ${show(lines)} combined: read ${show(o.Combined)}, want ${show(want)}`);
      if (lines.length && (o.Err || !same(o.Wire, want))) problems.push(`lines ${show(lines)} over HTTP: read ${show(o.Wire)} ${o.Err}, want ${show(want)}`);
    });
    ITEMS.forEach((xs, i) => {
      const o = out.sends[i];
      const want = sendArray(xs);
      if (want === undefined) {
        if (!o.Err) problems.push(`items ${show(xs)}: written as ${show(o.Text)}, but no header carries them`);
        // Refused only when nothing carries the items: no list of field values means them.
        if (xs.every(carried)) problems.push(`items ${show(xs)}: refused although carried`);
      } else if (o.Err || o.Text !== want || !same(o.Back, xs)) problems.push(`items ${show(xs)}: wrote ${show(o.Text)}, read back ${show(o.Back)} ${o.Err}`);
    });
    VALUES.forEach((s, i) => {
      const o = out.values[i];
      const want = sendValue(s);
      if (want === undefined ? !o.Err : o.Err || o.Back !== s) problems.push(`value ${show(s)}: ${show(o)}`);
    });
    COOKIES.forEach((xs, i) => {
      if (!xs.every((x) => [...x].every(cookieOctet))) return;
      if (!same(out.cookies[i], xs)) problems.push(`cookie ${show(xs)}: read ${show(out.cookies[i])}`);
    });

    const forms: { Status: number; Body: string }[] = out.forms;
    const parse = (b: string) => [...new URLSearchParams(b).entries()];
    if (forms[0].Status !== 200 || show(parse(forms[0].Body).sort()) !== show([["name", "n"], ["tags", "a"], ["tags", "b"]])) problems.push(`form 0: ${show(forms[0])}`);
    if (forms[1].Status !== 200 || show(parse(forms[1].Body).sort()) !== show([["extra", "x"], ["name", ""], ["tags", ""]])) problems.push(`form 1: ${show(forms[1])}`);
    if (forms[2].Status !== 400) problems.push(`form without its required array: ${show(forms[2])}`);
    if (forms[3].Status !== 400) problems.push(`form with a single value given twice: ${show(forms[3])}`);
    const refused: string[] = out.refused;
    if (!/empty array/.test(refused[0]) || !/empty array/.test(refused[1]) || refused[2] !== "") problems.push(`form writer: ${show(refused)}`);
    expect(problems).toEqual([]);
  }, 600_000);
});
