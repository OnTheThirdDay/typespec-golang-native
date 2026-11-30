// Command petstore serves the Swagger Petstore contract (main.tsp) with an in-memory store.
//
//	tsp compile .            # generates ./api
//	go run . -addr :3002
//	curl -H 'api_key: demo-key' http://127.0.0.1:3002/api/v3/store/inventory
//
// Credentials are demo values: the header API key "demo-key" and the OAuth2 access token
// "demo-token" (Authorization: Bearer demo-token).
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"log"
	"net/http"
	"slices"
	"sync"
	"time"

	"example.com/petstore/api"
	"example.com/petstore/api/tsgo"
)

const (
	demoKey   = "demo-key"
	demoToken = "demo-token"
)

// store implements api.StrictServerInterface.
type store struct {
	mu     sync.Mutex
	nextID int64
	pets   map[int64]api.Pet
	images map[int64]int // uploaded image sizes
	orders map[int64]api.Order
	users  map[string]api.User
}

func newStore() *store {
	return &store{nextID: 1, pets: map[int64]api.Pet{}, images: map[int64]int{}, orders: map[int64]api.Order{}, users: map[string]api.User{}}
}

func (s *store) id(id *int64) int64 {
	if id != nil {
		return *id
	}
	for {
		s.nextID++
		if _, taken := s.pets[s.nextID]; !taken {
			return s.nextID
		}
	}
}

// ------------------------------------------------------------------ pets

func (s *store) AddPet(_ context.Context, r api.AddPetRequestObject) (api.AddPetResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	p := r.Body
	id := s.id(p.ID)
	p.ID = &id
	s.pets[id] = p
	return api.AddPet200JSONResponse{Body: p}, nil
}

func (s *store) UpdatePet(_ context.Context, r api.UpdatePetRequestObject) (api.UpdatePetResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if r.Body.ID == nil {
		return api.UpdatePet400Response{}, nil
	}
	if _, ok := s.pets[*r.Body.ID]; !ok {
		return api.UpdatePet404Response{}, nil
	}
	s.pets[*r.Body.ID] = r.Body
	return api.UpdatePet200JSONResponse{Body: r.Body}, nil
}

func (s *store) sortedPets(keep func(api.Pet) bool) []api.Pet {
	out := []api.Pet{}
	for _, p := range s.pets {
		if keep(p) {
			out = append(out, p)
		}
	}
	slices.SortFunc(out, func(a, b api.Pet) int { return int(*a.ID - *b.ID) })
	return out
}

func (s *store) FindPetsByStatus(_ context.Context, r api.FindPetsByStatusRequestObject) (api.FindPetsByStatusResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	return api.FindPetsByStatus200JSONResponse{Body: s.sortedPets(func(p api.Pet) bool {
		return p.Status != nil && string(*p.Status) == string(r.Status)
	})}, nil
}

func (s *store) FindPetsByTags(_ context.Context, r api.FindPetsByTagsRequestObject) (api.FindPetsByTagsResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	return api.FindPetsByTags200JSONResponse{Body: s.sortedPets(func(p api.Pet) bool {
		for _, t := range deref(p.Tags) {
			if t.Name != nil && slices.Contains(r.Tags, *t.Name) {
				return true
			}
		}
		return false
	})}, nil
}

func (s *store) DeletePet(_ context.Context, r api.DeletePetRequestObject) (api.DeletePetResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if _, ok := s.pets[r.PetID]; !ok {
		return api.DeletePet400Response{}, nil
	}
	delete(s.pets, r.PetID)
	delete(s.images, r.PetID)
	return api.DeletePet200Response{}, nil
}

func (s *store) GetPetByID(_ context.Context, r api.GetPetByIDRequestObject) (api.GetPetByIDResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	p, ok := s.pets[r.PetID]
	if !ok {
		return api.GetPetByID404Response{}, nil
	}
	return api.GetPetByID200JSONResponse{Body: p}, nil
}

func (s *store) UpdatePetWithForm(_ context.Context, r api.UpdatePetWithFormRequestObject) (api.UpdatePetWithFormResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	p, ok := s.pets[r.PetID]
	if !ok {
		return api.UpdatePetWithForm400Response{}, nil
	}
	if r.Name != nil {
		p.Name = *r.Name
	}
	if r.Status != nil {
		status := api.PetStatus(*r.Status)
		if !status.Valid() {
			return api.UpdatePetWithForm400Response{}, nil
		}
		p.Status = &status
	}
	s.pets[r.PetID] = p
	return api.UpdatePetWithForm200JSONResponse{Body: p}, nil
}

func (s *store) UploadFile(_ context.Context, r api.UploadFileRequestObject) (api.UploadFileResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if _, ok := s.pets[r.PetID]; !ok {
		return api.UploadFile404Response{}, nil
	}
	size := len(deref(r.Body))
	s.images[r.PetID] = size
	message := fmt.Sprintf("received %d bytes", size)
	if r.AdditionalMetadata != nil {
		message += " (" + *r.AdditionalMetadata + ")"
	}
	return api.UploadFile200JSONResponse{Body: api.APIResponse{Code: tsgo.Ptr[int32](200), Type: tsgo.Ptr("image"), Message: &message}}, nil
}

// ------------------------------------------------------------------ store

func (s *store) GetInventory(context.Context, api.GetInventoryRequestObject) (api.GetInventoryResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	counts := map[string]int32{}
	for _, p := range s.pets {
		if p.Status != nil {
			counts[string(*p.Status)]++
		}
	}
	return api.GetInventory200JSONResponse{Body: counts}, nil
}

func (s *store) PlaceOrder(_ context.Context, r api.PlaceOrderRequestObject) (api.PlaceOrderResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if r.Body == nil || r.Body.PetID == nil {
		return api.PlaceOrder400Response{}, nil
	}
	if _, ok := s.pets[*r.Body.PetID]; !ok {
		return api.PlaceOrder422Response{}, nil
	}
	o := *r.Body
	id := int64(len(s.orders) + 1)
	if o.ID != nil {
		id = *o.ID
	}
	o.ID = &id
	if o.Status == nil {
		o.Status = tsgo.Ptr(api.OrderStatusPlaced)
	}
	s.orders[id] = o
	return api.PlaceOrder200JSONResponse{Body: o}, nil
}

func (s *store) DeleteOrder(_ context.Context, r api.DeleteOrderRequestObject) (api.DeleteOrderResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if _, ok := s.orders[r.OrderID]; !ok {
		return api.DeleteOrder404Response{}, nil
	}
	delete(s.orders, r.OrderID)
	return api.DeleteOrder200Response{}, nil
}

func (s *store) GetOrderByID(_ context.Context, r api.GetOrderByIDRequestObject) (api.GetOrderByIDResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	o, ok := s.orders[r.OrderID]
	if !ok {
		return api.GetOrderByID404Response{}, nil
	}
	return api.GetOrderByID200JSONResponse{Body: o}, nil
}

// ------------------------------------------------------------------ users

func (s *store) CreateUser(_ context.Context, r api.CreateUserRequestObject) (api.CreateUserResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	u := deref(r.Body)
	if u.Username == nil {
		return api.CreateUserDefaultResponse{StatusCode: http.StatusUnprocessableEntity}, nil
	}
	s.users[*u.Username] = u
	return api.CreateUser200JSONResponse{Body: u}, nil
}

func (s *store) CreateUsersWithListInput(_ context.Context, r api.CreateUsersWithListInputRequestObject) (api.CreateUsersWithListInputResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	users := deref(r.Body)
	for _, u := range users {
		if u.Username == nil {
			return api.CreateUsersWithListInputDefaultResponse{StatusCode: http.StatusUnprocessableEntity}, nil
		}
	}
	for _, u := range users {
		s.users[*u.Username] = u
	}
	if len(users) == 0 {
		return api.CreateUsersWithListInputDefaultResponse{StatusCode: http.StatusUnprocessableEntity}, nil
	}
	return api.CreateUsersWithListInput200JSONResponse{Body: users[len(users)-1]}, nil
}

func (s *store) LoginUser(_ context.Context, r api.LoginUserRequestObject) (api.LoginUserResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if r.Username == nil || r.Password == nil {
		return api.LoginUser400Response{}, nil
	}
	u, ok := s.users[*r.Username]
	if !ok || u.Password == nil || *u.Password != *r.Password {
		return api.LoginUser400Response{}, nil
	}
	expires := time.Date(2030, 1, 1, 0, 0, 0, 0, time.UTC)
	return api.LoginUser200JSONResponse{Body: "logged in user session: " + *r.Username, XRateLimit: tsgo.Ptr[int32](5000), XExpiresAfter: &expires}, nil
}

func (s *store) LogoutUser(context.Context, api.LogoutUserRequestObject) (api.LogoutUserResponseObject, error) {
	return api.LogoutUser200Response{}, nil
}

func (s *store) DeleteUser(_ context.Context, r api.DeleteUserRequestObject) (api.DeleteUserResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if _, ok := s.users[r.Username]; !ok {
		return api.DeleteUser404Response{}, nil
	}
	delete(s.users, r.Username)
	return api.DeleteUser200Response{}, nil
}

func (s *store) GetUserByName(_ context.Context, r api.GetUserByNameRequestObject) (api.GetUserByNameResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	u, ok := s.users[r.Username]
	if !ok {
		return api.GetUserByName404Response{}, nil
	}
	return api.GetUserByName200JSONResponse{Body: u}, nil
}

func (s *store) UpdateUser(_ context.Context, r api.UpdateUserRequestObject) (api.UpdateUserResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if _, ok := s.users[r.Username]; !ok {
		return api.UpdateUser404Response{}, nil
	}
	if r.Body == nil {
		return api.UpdateUser400Response{}, nil
	}
	u := *r.Body
	u.Username = &r.Username
	s.users[r.Username] = u
	return api.UpdateUser200Response{}, nil
}

func deref[T any](p *T) T {
	if p == nil {
		var zero T
		return zero
	}
	return *p
}

// authenticate accepts an operation when one of its security requirements is met: the header
// API key, or the OAuth2 access token as a bearer token. It runs before the body is decoded.
func authenticate(ctx context.Context, r *http.Request, op tsgo.OperationInfo) (context.Context, error) {
	for _, req := range op.Security {
		met := true
		for _, scheme := range req {
			switch scheme.Type {
			case "apiKey":
				met = met && r.Header.Get(scheme.Name) == demoKey
			case "oauth2":
				met = met && r.Header.Get("Authorization") == "Bearer "+demoToken
			default:
				met = false
			}
		}
		if met {
			return ctx, nil
		}
	}
	return nil, tsgo.Unauthenticated(errors.New("missing or invalid credentials"))
}

// handler serves the API under the contract's server path, /api/v3 (@server URLs are
// deployment configuration, not applied by the generated handler).
func handler(s *store) http.Handler {
	mux := http.NewServeMux()
	mux.Handle("/api/v3/", http.StripPrefix("/api/v3", api.NewHandler(s, api.ServerOptions{Authenticate: authenticate})))
	return mux
}

func main() {
	addr := flag.String("addr", "127.0.0.1:3002", "listen address")
	flag.Parse()
	log.Printf("petstore on http://%s/api/v3 (api_key: %s, Bearer %s)", *addr, demoKey, demoToken)
	log.Fatal(http.ListenAndServe(*addr, handler(newStore())))
}
