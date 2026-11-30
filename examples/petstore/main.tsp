import "@typespec/http";
import "@typespec/openapi";

using Http;
using OpenAPI;

/** Petstore API for managing pets, orders, and users. */
@service(#{ title: "Petstore" })
@info(#{
  version: "1.0.0",
  license: #{
    name: "Apache 2.0",
    url: "https://www.apache.org/licenses/LICENSE-2.0.html",
  },
})
@server("http://127.0.0.1:3002/api/v3")
namespace Petstore;

model petstore_auth
  is OAuth2Auth<[
    {
      type: OAuth2FlowType.implicit;
      authorizationUrl: "https://example.invalid/oauth/authorize";
      scopes: ["write:pets", "read:pets"];
    }
  ]>;
model api_key is ApiKeyAuth<ApiKeyLocation.header, "api_key">;

/** Purchase order for a pet. */
model Order {
  /** Order identifier. The Petstore example assigns one if omitted when placing an order. */
  id?: int64;

  /** Identifier of the pet being ordered. */
  petId?: int64;

  /** Number of pets requested in the order. */
  quantity?: int32;

  /** Scheduled shipping date and time. */
  shipDate?: utcDateTime;

  /** Order Status */
  status?: "placed" | "approved" | "delivered";

  /** Whether the order has been completed. */
  complete?: boolean;
}

/** Group used to classify pets in the store. */
model Category {
  /** Numeric identifier for the category. */
  id?: int64;

  /** Display name of the category. */
  name?: string;
}

/** User profile for Petstore account operations. */
model User {
  /** Numeric identifier supplied with the profile. */
  id?: int64;

  /** Account name used to look up and update the profile. */
  username?: string;

  /** User's given name. */
  firstName?: string;

  /** User's family name. */
  lastName?: string;

  /** Email address for contacting the user. */
  email?: string;

  /** Password supplied on writes. The Petstore example discards it before saving or returning the profile. */
  password?: string;

  /** Phone number for contacting the user. */
  phone?: string;

  /** User Status */
  userStatus?: int32;
}

/** Label attached to a pet for filtering. */
model Tag {
  /** Numeric identifier for the tag. */
  id?: int64;

  /** Label matched by the tag search. */
  name?: string;
}

/** Pet record stored in the catalog. */
model Pet {
  /** Pet identifier. The Petstore example assigns one when a new pet omits it. */
  id?: int64;

  /** Display name of the pet. */
  name: string;

  /** Category assigned to the pet. */
  category?: Category;

  /** URLs of photos associated with the pet. Uploaded image bytes are stored separately. */
  photoUrls: string[];

  /** Labels used to find the pet by tag. */
  tags?: Tag[];

  /** Availability used for status filtering and inventory counts. */
  status?: "available" | "pending" | "sold";
}

/** Result returned after uploading a pet image. */
model ApiResponse {
  /** Result code included in the upload response body. */
  code?: int32;

  /** Label identifying the response type. The Petstore example uses `demo`. */
  type?: string;

  /** Human-readable description of the upload result. */
  message?: string;
}

/** Add a new pet to the store. */
@tag("pet")
@route("/pet")
@post
@summary("Add a new pet to the store.")
@useAuth(petstore_auth)
op addPet(
  @header contentType: "application/json" | "application/x-www-form-urlencoded",

  /** Create a new pet in the store */
  @body body: Pet,
):
  | Pet
  | BadRequestResponse
  | {
      @statusCode statusCode: 422;
    }
  | UnexpectedError;

/** Update an existing pet by Id. */
@tag("pet")
@route("/pet")
@put
@summary("Update an existing pet.")
@useAuth(petstore_auth)
op updatePet(
  @header contentType: "application/json" | "application/x-www-form-urlencoded",

  /** Update an existent pet in the store */
  @body body: Pet,
):
  | Pet
  | BadRequestResponse
  | NotFoundResponse
  | {
      @statusCode statusCode: 422;
    }
  | UnexpectedError;

/** Defaults to available when status is omitted. */
@tag("pet")
@route("/pet/findByStatus")
@get
@summary("Finds Pets by status.")
@useAuth(petstore_auth)
op findPetsByStatus(
  /** Status values that need to be considered for filter */
  @query(#{ explode: true }) status:
    | "available"
    | "pending"
    | "sold" = "available",
): Body<Pet[]> | BadRequestResponse | UnexpectedError;

/** Repeat the tags query parameter to search for several tags. */
@tag("pet")
@route("/pet/findByTags")
@get
@summary("Finds Pets by tags.")
@useAuth(petstore_auth)
op findPetsByTags(
  /** Tags to filter by */
  @query(#{ explode: true }) tags: string[],
): Body<Pet[]> | BadRequestResponse | UnexpectedError;

/** Delete a pet. */
@tag("pet")
@route("/pet/{petId}")
@delete
@summary("Deletes a pet.")
@useAuth(petstore_auth)
op deletePet(
  @header api_key?: string,

  /** Pet id to delete */
  @path petId: int64,
): OkResponse | BadRequestResponse | UnexpectedError;

/** Returns a single pet. */
@tag("pet")
@route("/pet/{petId}")
@get
@summary("Find pet by ID.")
@useAuth(api_key | petstore_auth)
op getPetById(
  /** ID of pet to return */
  @path petId: int64,
): Pet | BadRequestResponse | NotFoundResponse | UnexpectedError;

@tag("pet")
@route("/pet/{petId}")
@post
@summary("Updates a pet using query parameters.")
@useAuth(petstore_auth)
op updatePetWithForm(
  /** ID of pet that needs to be updated */
  @path petId: int64,

  /** Name of pet that needs to be updated */
  @query(#{ explode: true }) name?: string,

  /** Status of pet that needs to be updated */
  @query(#{ explode: true }) status?: string,
): Pet | BadRequestResponse | UnexpectedError;

/** Upload image of the pet. */
@tag("pet")
@route("/pet/{petId}/uploadImage")
@post
@summary("Uploads an image.")
@useAuth(petstore_auth)
op uploadFile(
  /** ID of pet to update */
  @path petId: int64,

  /** Additional Metadata */
  @query(#{ explode: true }) additionalMetadata?: string,

  @header contentType?: "application/octet-stream",
  @body body?: bytes,
): ApiResponse | BadRequestResponse | NotFoundResponse | UnexpectedError;

/** Returns a map of status codes to quantities. */
@tag("store")
@route("/store/inventory")
@get
@summary("Returns pet inventories by status.")
@useAuth(api_key)
op getInventory(): Body<Record<int32>> | UnexpectedError;

/** Place a new order in the store. */
@tag("store")
@route("/store/order")
@post
@summary("Place an order for a pet.")
op placeOrder(
  @header contentType?:
    | "application/json"
    | "application/x-www-form-urlencoded",
  @body body?: Order,
):
  | Order
  | BadRequestResponse
  | {
      @statusCode statusCode: 422;
    }
  | UnexpectedError;

@tag("store")
@route("/store/order/{orderId}")
@delete
@summary("Delete purchase order by identifier.")
op deleteOrder(
  /** ID of the order that needs to be deleted */
  @path orderId: int64,
): OkResponse | BadRequestResponse | NotFoundResponse | UnexpectedError;

@tag("store")
@route("/store/order/{orderId}")
@get
@summary("Find purchase order by ID.")
op getOrderById(
  /** ID of order that needs to be fetched */
  @path orderId: int64,
): Order | BadRequestResponse | NotFoundResponse | UnexpectedError;

@tag("user")
@route("/user")
@post
@summary("Create user.")
op createUser(
  @header contentType?:
    | "application/json"
    | "application/x-www-form-urlencoded",

  /** Created user object */
  @body body?: User,
): User | UnexpectedError;

/** Creates list of users with given input array. */
@tag("user")
@route("/user/createWithList")
@post
@summary("Creates list of users with given input array.")
op createUsersWithListInput(@body body?: User[]): User | UnexpectedError;

/** Log into the system. */
@tag("user")
@route("/user/login")
@get
@summary("Logs user into the system.")
op loginUser(
  /** The user name for login */
  @query(#{ explode: true }) username?: string,

  /** The password for login in clear text */
  @query(#{ explode: true }) password?: string,
):
  | {
      /** calls per hour allowed by the user */
      @header("X-Rate-Limit") XRateLimit?: int32;

      /** date in UTC when token expires */
      @encode(DateTimeKnownEncoding.rfc3339)
      @header("X-Expires-After")
      XExpiresAfter?: utcDateTime;

      @header contentType: "application/json";
      @body body: string;
    }
  | BadRequestResponse
  | UnexpectedError;

/** Log user out of the system. */
@tag("user")
@route("/user/logout")
@get
@summary("Logs out current logged in user session.")
op logoutUser(): OkResponse | UnexpectedError;

@tag("user")
@route("/user/{username}")
@delete
@summary("Delete user resource.")
op deleteUser(
  /** The name that needs to be deleted */
  @path username: string,
): OkResponse | BadRequestResponse | NotFoundResponse | UnexpectedError;

/** Get user detail based on username. */
@tag("user")
@route("/user/{username}")
@get
@summary("Get user by user name.")
op getUserByName(
  /** The name that needs to be fetched. Use user1 for testing */
  @path username: string,
): User | BadRequestResponse | NotFoundResponse | UnexpectedError;

@tag("user")
@route("/user/{username}")
@put
@summary("Update user resource.")
op updateUser(
  /** name that need to be deleted */
  @path username: string,

  @header contentType?:
    | "application/json"
    | "application/x-www-form-urlencoded",

  /** Update an existent user in the store */
  @body body?: User,
): OkResponse | BadRequestResponse | NotFoundResponse | UnexpectedError;

@error
@doc("Unexpected error")
model UnexpectedError {
  @body body: void;
}
