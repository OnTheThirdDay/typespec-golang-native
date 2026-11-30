package main

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
)

type client struct {
	t *testing.T
	h http.Handler
}

// do sends a request to /api/v3<path>; auth is "", "key" (api_key header) or "bearer".
func (c client) do(method, path, auth, contentType, body string) (int, string, http.Header) {
	c.t.Helper()
	req := httptest.NewRequest(method, "/api/v3"+path, strings.NewReader(body))
	if contentType != "" {
		req.Header.Set("Content-Type", contentType)
	}
	switch auth {
	case "key":
		req.Header.Set("api_key", demoKey)
	case "bearer":
		req.Header.Set("Authorization", "Bearer "+demoToken)
	}
	rec := httptest.NewRecorder()
	c.h.ServeHTTP(rec, req)
	b, _ := io.ReadAll(rec.Body)
	return rec.Code, strings.TrimSpace(string(b)), rec.Header()
}

func newClient(t *testing.T) client { return client{t, handler(newStore())} }

// Scenario: create, read, update (JSON and form), search, upload an image and delete a pet.
func TestPetLifecycle(t *testing.T) {
	c := newClient(t)
	code, body, _ := c.do("POST", "/pet", "bearer", "application/json", `{"id":10,"name":"doggie","photoUrls":["p1"],"status":"available","tags":[{"id":1,"name":"good"}]}`)
	if code != 200 || body != `{"id":10,"name":"doggie","photoUrls":["p1"],"tags":[{"id":1,"name":"good"}],"status":"available"}` {
		t.Fatalf("add: %d %s", code, body)
	}
	// The API key or the bearer token may read a pet.
	for _, auth := range []string{"key", "bearer"} {
		if code, body, _ := c.do("GET", "/pet/10", auth, "", ""); code != 200 || !strings.Contains(body, `"name":"doggie"`) {
			t.Fatalf("get with %s: %d %s", auth, code, body)
		}
	}
	// A form body: object-valued fields are JSON text, repeated fields are arrays.
	form := url.Values{"id": {"10"}, "name": {"rex"}, "category": {`{"id":2,"name":"dogs"}`}, "photoUrls": {"p1", "p2"}, "status": {"pending"}}
	if code, body, _ := c.do("PUT", "/pet", "bearer", "application/x-www-form-urlencoded", form.Encode()); code != 200 || body != `{"id":10,"name":"rex","category":{"id":2,"name":"dogs"},"photoUrls":["p1","p2"],"status":"pending"}` {
		t.Fatalf("update with a form: %d %s", code, body)
	}
	if code, body, _ := c.do("GET", "/pet/findByStatus?status=pending", "bearer", "", ""); code != 200 || !strings.Contains(body, `"name":"rex"`) {
		t.Fatalf("find by status: %d %s", code, body)
	}
	if _, body, _ := c.do("GET", "/pet/findByStatus?status=available", "bearer", "", ""); body != "[]" {
		t.Fatalf("rex is pending: %s", body)
	}
	// The contract declares status as required (`status: … = "available"`, without `?`).
	if code, _, _ := c.do("GET", "/pet/findByStatus", "bearer", "", ""); code != 400 {
		t.Fatalf("missing status: %d", code)
	}
	if code, body, _ := c.do("POST", "/pet/10?name=max&status=sold", "bearer", "", ""); code != 200 || !strings.Contains(body, `"name":"max"`) || !strings.Contains(body, `"status":"sold"`) {
		t.Fatalf("update with query parameters: %d %s", code, body)
	}
	if code, body, _ := c.do("POST", "/pet/10/uploadImage?additionalMetadata=front", "bearer", "application/octet-stream", "\x89PNG"); code != 200 || body != `{"code":200,"type":"image","message":"received 4 bytes (front)"}` {
		t.Fatalf("upload: %d %s", code, body)
	}
	if code, _, _ := c.do("DELETE", "/pet/10", "bearer", "", ""); code != 200 {
		t.Fatalf("delete: %d", code)
	}
	if code, _, _ := c.do("GET", "/pet/10", "key", "", ""); code != 404 {
		t.Fatalf("deleted pet: %d", code)
	}
	if code, _, _ := c.do("POST", "/pet/10/uploadImage", "bearer", "application/octet-stream", "x"); code != 404 {
		t.Fatalf("upload to a missing pet: %d", code)
	}
}

func TestFindByTags(t *testing.T) {
	c := newClient(t)
	for _, p := range []string{
		`{"id":1,"name":"a","photoUrls":[],"tags":[{"name":"x"}]}`,
		`{"id":2,"name":"b","photoUrls":[],"tags":[{"name":"y"}]}`,
		`{"id":3,"name":"c","photoUrls":[]}`,
	} {
		if code, body, _ := c.do("POST", "/pet", "bearer", "application/json", p); code != 200 {
			t.Fatalf("%d %s", code, body)
		}
	}
	var pets []struct{ Name string }
	_, body, _ := c.do("GET", "/pet/findByTags?tags=x&tags=y", "bearer", "", "")
	if err := json.Unmarshal([]byte(body), &pets); err != nil || len(pets) != 2 || pets[0].Name != "a" || pets[1].Name != "b" {
		t.Fatalf("%s %v", body, err)
	}
	if code, _, _ := c.do("GET", "/pet/findByTags", "bearer", "", ""); code != 400 {
		t.Fatalf("required tags: %d", code)
	}
}

// Scenario: requests without credentials, with malformed or invalid bodies.
// Guarantees: missing credentials are rejected with 401 before the body is decoded; with them a
// malformed body is a 400; neither creates a pet.
func TestAuthorizationBeforeBodyDecoding(t *testing.T) {
	c := newClient(t)
	if code, _, _ := c.do("POST", "/pet", "", "application/json", `{not json`); code != 401 {
		t.Fatalf("no credentials: %d", code)
	}
	if code, _, _ := c.do("POST", "/pet", "key", "application/json", `{"name":"x","photoUrls":[]}`); code != 401 {
		t.Fatalf("the API key does not grant addPet: %d", code)
	}
	if code, _, _ := c.do("POST", "/pet", "bearer", "application/json", `{not json`); code != 400 {
		t.Fatalf("malformed body: %d", code)
	}
	if code, _, _ := c.do("POST", "/pet", "bearer", "application/json", `{"name":"x"}`); code != 400 {
		t.Fatalf("missing photoUrls: %d", code)
	}
	if code, _, _ := c.do("POST", "/pet", "bearer", "application/json", `{"name":"x","photoUrls":[],"status":"lost"}`); code != 400 {
		t.Fatalf("undeclared status: %d", code)
	}
	if code, _, _ := c.do("GET", "/store/inventory", "bearer", "", ""); code != 401 {
		t.Fatalf("the inventory requires the API key: %d", code)
	}
	if _, body, _ := c.do("GET", "/store/inventory", "key", "", ""); body != "{}" {
		t.Fatalf("no pet was created: %s", body)
	}
}

func TestOrders(t *testing.T) {
	c := newClient(t)
	c.do("POST", "/pet", "bearer", "application/json", `{"id":7,"name":"p","photoUrls":[],"status":"available"}`)
	// An order as a form; the status defaults to placed.
	form := url.Values{"petId": {"7"}, "quantity": {"2"}, "shipDate": {"2026-01-02T03:04:05Z"}}
	code, body, _ := c.do("POST", "/store/order", "", "application/x-www-form-urlencoded", form.Encode())
	if code != 200 || body != `{"id":1,"petId":7,"quantity":2,"shipDate":"2026-01-02T03:04:05Z","status":"placed"}` {
		t.Fatalf("place: %d %s", code, body)
	}
	if code, _, _ := c.do("POST", "/store/order", "", "application/json", `{"petId":99}`); code != 422 {
		t.Fatalf("unknown pet: %d", code)
	}
	if code, _, _ := c.do("POST", "/store/order", "", "application/json", `{"petId":"x"}`); code != 400 {
		t.Fatalf("invalid petId: %d", code)
	}
	if code, body, _ := c.do("GET", "/store/order/1", "", "", ""); code != 200 || !strings.Contains(body, `"quantity":2`) {
		t.Fatalf("get: %d %s", code, body)
	}
	if _, body, _ := c.do("GET", "/store/inventory", "key", "", ""); body != `{"available":1}` {
		t.Fatalf("inventory: %s", body)
	}
	if code, _, _ := c.do("DELETE", "/store/order/1", "", "", ""); code != 200 {
		t.Fatalf("delete: %d", code)
	}
	if code, _, _ := c.do("GET", "/store/order/1", "", "", ""); code != 404 {
		t.Fatalf("deleted order: %d", code)
	}
	if code, _, _ := c.do("GET", "/store/order/one", "", "", ""); code != 400 {
		t.Fatalf("orderId is an int64: %d", code)
	}
}

func TestUsers(t *testing.T) {
	c := newClient(t)
	if code, _, _ := c.do("POST", "/user", "", "application/json", `{"username":"ann","password":"pw","email":"ann@example.com"}`); code != 200 {
		t.Fatalf("create: %d", code)
	}
	if code, _, _ := c.do("POST", "/user/createWithList", "", "application/json", `[{"username":"bob"},{"username":"cy"}]`); code != 200 {
		t.Fatalf("create with list: %d", code)
	}
	code, body, header := c.do("GET", "/user/login?username=ann&password=pw", "", "", "")
	if code != 200 || body != `"logged in user session: ann"` || header.Get("X-Rate-Limit") != "5000" || header.Get("X-Expires-After") != "2030-01-01T00:00:00Z" {
		t.Fatalf("login: %d %s %v", code, body, header)
	}
	if code, _, _ := c.do("GET", "/user/login?username=ann&password=wrong", "", "", ""); code != 400 {
		t.Fatalf("wrong password: %d", code)
	}
	// A form update; the path names the user.
	if code, _, _ := c.do("PUT", "/user/bob", "", "application/x-www-form-urlencoded", "firstName=Bob&userStatus=1"); code != 200 {
		t.Fatalf("update: %d", code)
	}
	if _, body, _ := c.do("GET", "/user/bob", "", "", ""); body != `{"username":"bob","firstName":"Bob","userStatus":1}` {
		t.Fatalf("updated user: %s", body)
	}
	if code, _, _ := c.do("GET", "/user/logout", "", "", ""); code != 200 {
		t.Fatalf("logout: %d", code)
	}
	if code, _, _ := c.do("DELETE", "/user/cy", "", "", ""); code != 200 {
		t.Fatalf("delete: %d", code)
	}
	if code, _, _ := c.do("GET", "/user/cy", "", "", ""); code != 404 {
		t.Fatalf("deleted user: %d", code)
	}
	if code, _, _ := c.do("PUT", "/user/nobody", "", "application/json", `{}`); code != 404 {
		t.Fatalf("unknown user: %d", code)
	}
}
