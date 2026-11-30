# AshSwift

[![CI](https://github.com/SBLabsCo/ash_swift/actions/workflows/ci.yml/badge.svg)](https://github.com/SBLabsCo/ash_swift/actions/workflows/ci.yml)

**Type-safe Swift clients for [Ash](https://ash-hq.org) backends.**

AshSwift is an Elixir/Mix [Ash](https://ash-hq.org) extension that reads your Ash
resources and their RPC configuration and generates a type-safe **Swift** client —
`Codable` models plus `async`/`await` functions — so a native Apple (iOS/macOS)
app can talk to an Elixir/Ash backend with end-to-end type safety.

It is the Swift analog of
[ash_typescript](https://github.com/ash-project/ash_typescript): same
architecture, output language swapped. The generated Swift client talks JSON over
HTTP to the *same* RPC endpoint AshTypescript already serves, so a Swift client
and a TypeScript client stay wire-identical by construction.

> **Status: early, actively progressing.** Milestone 1 (the thin end-to-end happy
> path) is complete — core CRUD action types with typed inputs, ad-hoc field
> selection (incl. nested relationships), enums, typed get actions, custom headers,
> typed error handling, and a zero-dependency URLSession runtime. Milestone 2's
> **Powerful Reads** have landed: typed **sorting**, typed **filtering** (attribute
> and enum predicates plus `and`/`or`/`not` combinators), typed **pagination**
> (`OffsetPage`/`KeysetPage`, composing with filter and sort on one call), and
> **aggregates** and zero-argument **calculations** as selectable read fields
> (`count`/`exists`/`max`-style derived values plus computed calculations, decoded
> into the generated model like any other field). **Generic actions**
> (`:action`-type, command-style calls such as an auth bootstrap) also generate —
> with typed argument inputs (scalars, maps, and **arrays**, including arrays of
> constrained-map records that become nested input structs) and void/scalar/map
> returns — a `:map` return carrying `fields:` constraints decodes into a generated
> typed `Decodable` result struct (with a nested struct per `{:array, :map}` or
> nested constrained `:map` field)
> rather than an untyped dict; typed-record (resource/struct) *returns* take a
> required `fields:` selection and decode into the resource's generated model type.
> Under the
> hood, codegen now reads Ash's native API manifest (`Ash.Info.Manifest`) as its
> sole metadata source rather than walking resource reflection directly — see
> [ADR-0009](https://github.com/SBLabsCo/ash_swift/blob/main/docs/adr/0009-adopt-ash-info-manifest-as-codegen-ir.md).
> Embedded resources and deep relationships, typed (narrowed) queries, hooks, and
> real-time support are later milestones. See [`docs/prd/`](https://github.com/SBLabsCo/ash_swift/tree/main/docs/prd) for the
> roadmap and [GitHub Issues](https://github.com/SBLabsCo/ash_swift/issues) for
> what's in flight.

## Features

- **End-to-end type safety** — generated `Codable` models and `async`/`await`
  functions mean a backend schema change surfaces as a Swift compile error or a
  reviewable diff, not a runtime decode failure.
- **Reuses your existing RPC config** — reads the domain's `typescript_rpc`
  configuration, so you don't maintain a second list of exposed actions for Swift.
- **Core action types** — generates a callable function for each exposed
  read/list, get, create, update, and destroy action. List/read actions are
  fully typed (`async throws -> [T]` with field selection); get actions reflect
  `get?` / `get_by` / `not_found_error?` and return `T` or `T?` accordingly;
  create/update/destroy take compiler-enforced typed input structs.
- **`require_attributes`** — on an update (or soft destroy), accepted attributes
  are optional in the input struct, except those the action lists in
  `require_attributes`, which are non-optional (matching ash_typescript). On a
  create, a field is required only when the attribute is non-null, has no
  default, and isn't in `allow_nil_input`; `require_attributes` does not make a
  nullable or defaulted create field required, matching ash_typescript.
- **Action arguments** — an action's declared `argument`s generate typed input
  fields alongside (or instead of) its accepted attributes, mapped the same way
  as generic-action arguments, and independent of any same-named attribute's
  visibility. A create/update with `accept []` and only arguments gets a usable
  input struct. A **read** with arguments (list, paginated, or get) takes a typed
  `input:` — required when any argument is, optional otherwise — so the backend
  can narrow the result set inside the action: e.g.
  `rpc.library(input: LibraryInput(studentId: id), fields: ["id"])`. A
  **destroy** with arguments (or, for a soft destroy, accepted attributes) takes
  the same typed `input:` after its primary key:
  `rpc.archiveTodo(id: id, input: ArchiveTodoInput(reason: "done"))`. Reads and
  destroys without inputs keep their exact signatures.
- **Array attributes** — an `{:array, T}` attribute becomes a Swift array of `T`'s
  mapped type: `{:array, :string}` → `[String]`, `{:array, :integer}` → `[Int]`,
  and an array of a constrained atom → an array of the generated Swift enum. An
  array whose `nil_items?` constraint permits nil members carries the optionality
  on the element (`[String?]`), which is distinct from the array itself being
  optional. Arrays are excluded from the filter and sort surfaces — the operator
  generics describe scalar predicates, and Ash rejects ordering by an array. An
  array whose element type maps to no Swift type (a nested array, say) is omitted
  with a warning rather than emitted with a guessed type.
- **Generic actions** — command-style `:action`-type actions (e.g. an auth
  bootstrap like `requestMagicLink`) generate a callable function whose typed
  input struct is built from the action's *arguments*, returning the action's
  result: nothing (a side-effecting `async throws`), a scalar, or a JSON map.
  Arguments may be **arrays** — an array of a scalar becomes `[Scalar]`, and an
  array of a constrained map (a typed record) generates a nested input struct so
  the element is compiler-checked rather than untyped JSON (e.g. an
  `uploadStart(input:)` taking `[UploadStartClipsItem]`). On the return side, a
  `:map` result carrying `fields:` constraints decodes into a generated typed
  `Decodable` struct — `uploadStart` returns `UploadStartResult { videoId, clips:
  [UploadStartResultClipsItem] }` instead of an untyped `[String: AshJSON]` (an
  *unconstrained* map stays the untyped dict). A result field that is itself a
  constrained `:map` becomes its own nested struct, typed the same way all the
  way down (`recap: GuideResultRecap?`, with `chapters:
  [GuideResultRecapChaptersItem]`), optional unless the field sets
  `allow_nil?: false`; a constrained-map *argument* stays `[String: AshJSON]`. A generic action *returning* a
  resource (or a `:struct` that is an instance of one) takes a required
  `fields:` selection and returns the resource's generated model type as a
  non-optional (`summarizeRequired(fields:) -> Todo`), or **optional** (`Todo?`) when
  the action sets `allow_nil? true`. Array-of-resource returns
  are skipped with a warning. An **enum** — an `:atom` with `one_of`, or a named
  `Ash.Type.Enum` — in an argument, a typed result field or an array-of-map item
  field (or an array of one) generates a Swift enum named from its enclosing type
  and the field: a `status` result field of `studentGuide` becomes
  `StudentGuideResultStatus`, a `level` argument `StudentGuideLevel`. As with
  attribute enums, each use site gets its own enum, and a response value the
  enum doesn't list fails the call with `AshRpcError.decodingFailed` rather than
  falling back.
- **Ad-hoc field selection** — request only the fields a screen needs, including
  fields on nested relationships. Every model field is `Optional`, so unselected
  fields safely decode as `nil`.
- **Typed filtering** — read actions take an optional, type-safe `{Resource}Filter`
  where each attribute exposes only the operators its type supports (equality for
  booleans, comparisons for numbers and dates, membership for strings and enums),
  and nullable attributes add `isNil`. `:ci_string` attributes get
  `CiStringOperators` / `NullableCiStringOperators` (same operators and wire format
  as the string group; the backend compares `eq`/`notEq`/`in` case-insensitively and
  values are sent unmodified). Compound predicates compose through typed
  `and`/`or`/`not` combinators. Filtering an action off (`enable_filter?: false`)
  drops the parameter, so a forbidden filter is a compile error.
- **Typed sorting** — read actions take a typed sort over a generated
  sortable-field enum, with ascending/descending and nils-first/last ordering,
  gated per action by `enable_sort?`.
- **Typed pagination** — read actions with required pagination return
  `OffsetPage<T>` / `KeysetPage<T>` with typed page params and metadata. Reads that
  *support* pagination without requiring it gain an overloaded paginated variant:
  omit `page` for the bare `[T]` result, or pass `page` for the typed page — with
  `filter` and `sort` composing alongside `page` on the same call.
- **Aggregates & calculations as read fields** — a resource's public aggregates
  (`count`, `exists`, and field aggregates like `max` / `sum` / `first`) and its
  public zero-argument calculations generate as selectable, `Optional` model fields
  typed from their result (`count` → `Int`, `exists` → `Bool`, a field aggregate →
  that field's Swift type, a calculation → its return type, including a Swift enum
  when the derived type is an enum). Select them by name like any other field.
  Calculations that take arguments are deferred to a later milestone.
- **Faithful type mappings** — extended Ash types map to real Swift types
  (`Decimal`/`Date` → `String` for precision and format fidelity,
  `UtcDatetime` → `Date`, `Map` → typed JSON) rather than a blanket `String` fallback.
- **Backend enums become Swift enums** — exhaustive `switch` handling and
  autocomplete; reserved-keyword values are backtick-escaped.
- **Custom headers & typed errors** — per-client headers (e.g. auth tokens);
  backend failures surface as a thrown, typed `AshRpcError`.
- **Idiomatic Swift** — backend field and action names become Swift `camelCase`.
- **Zero-dependency runtime** — `AshSwiftRuntime` is hand-written over URLSession
  with no third-party dependencies, adding no supply-chain surface.
- **Pluggable transport** — swap the default URLSession transport for your own
  networking stack (e.g. Alamofire) via a protocol.
- **Deterministic, committable output** — regenerating with no schema change
  produces no diff.
- **Contract export for compatibility diffing** — `mix ash_swift.contract` renders
  the same codegen model as a stable, sorted JSON document instead of Swift, for a
  CI gate that diffs two revisions without churning on Swift-formatting noise. See
  [Usage step 4](#4-export-the-rpc-contract-for-compatibility-diffing).

Typed (narrowed) queries, embedded resources,
lifecycle hooks, and Phoenix Channel support are planned for upcoming milestones —
see [`docs/prd/`](https://github.com/SBLabsCo/ash_swift/tree/main/docs/prd).

## Why

A developer building a native Apple app against an Ash backend has, until now, had
to hand-write Swift request/response models and networking that mirror the
backend's resources and actions. That hand-written layer drifts out of sync the
moment the backend changes — a renamed attribute, a new required argument, a
changed enum — and the mismatch surfaces as a runtime decode failure, not a
compile error. AshSwift removes that layer: regenerate, and a schema change shows
up as a reviewable diff and (where it matters) a compile error.

## How it works

The repo is two packages in one (a monorepo):

1. **AshSwift** — the Elixir/Mix Ash extension that performs codegen. A Mix task,
   `mix ash_swift.codegen`, reads your resources and actions from Ash's native,
   language-agnostic API manifest (`Ash.Info.Manifest`) — gated by the domain's
   existing `typescript_rpc` configuration for which actions to expose — and writes
   Swift source to a directory you choose.
2. **AshSwiftRuntime** — a small, hand-written Swift package
   (`Sources/AshSwiftRuntime/`) that the generated client depends on at runtime:
   the base RPC client, request/response handling, error decoding, and config.
   **Zero third-party dependencies.**

AshSwift reuses AshTypescript's language-agnostic RPC runtime, its
`typescript_rpc` DSL, and its HTTP endpoint unchanged — it adds only the Swift
codegen layer and the Swift runtime.
No new server endpoint is built.

## Requirements

**Backend (codegen):**

- Elixir 1.17+
- Ash 3.29+ (codegen reads `Ash.Info.Manifest`, added in 3.29 — ADR-0009)
- AshTypescript ~> 0.17 (reuses its RPC runtime and `typescript_rpc` DSL)
- A Phoenix app serving the AshTypescript RPC endpoint for the client to call at runtime

**Client (generated Swift + runtime):**

- Swift 5.9+
- iOS 16+ / macOS 13+

The platform baseline reflects `async`/`await` and modern `Codable`; confirm it
against your app's deployment target.

## Usage

### 1. Add the extension to your Ash project

In your backend's `mix.exs`:

```elixir
defp deps do
  [
    {:ash_swift, "~> 0.1"}
  ]
end
```

AshSwift reads your existing `typescript_rpc` configuration, so you don't maintain
a second list of exposed actions for Swift:

```elixir
defmodule MyApp.Domain do
  use Ash.Domain, extensions: [AshTypescript.Rpc]

  typescript_rpc do
    resource MyApp.Todo do
      rpc_action :list_todos, :read
      rpc_action :get_todo, :get_by_id
      rpc_action :create_todo, :create
      rpc_action :update_todo, :update
      rpc_action :destroy_todo, :destroy
      rpc_action :request_magic_link, :request_magic_link  # generic :action
    end
  end

  # ...
end
```

### 2. Generate the Swift client

```sh
# Write to the configured output dir (default: swift/Generated)
mix ash_swift.codegen

# Or point it at your iOS app's source tree
mix ash_swift.codegen --output ../MyiOSApp/Sources/Generated

# Verify the committed Swift is up to date (for CI)
mix ash_swift.codegen --check
```

Configure the default output directory in `config/config.exs`:

```elixir
config :ash_swift, output_dir: "swift/Generated"
```

Output is **deterministic and written change-only** — regenerating with no schema
change produces no diff, so committing the generated Swift surfaces schema changes
as reviewable diffs.
Two files are emitted: `AshRpcTypes.swift` (the `Codable` models) and
`AshRpcFunctions.swift` (the RPC functions).

### 3. Add the runtime to your iOS app

Add `AshSwiftRuntime` via Swift Package Manager, and add the generated files to a
target that depends on it. Platform baseline is **iOS 16+ / macOS 13+,
Swift 5.9+** (`async`/`await` and modern `Codable`).

### 4. Export the RPC contract for compatibility diffing

`mix ash_swift.codegen` (step 2) renders the codegen model into Swift; `mix
ash_swift.contract` renders the *same* model as a stable, sorted JSON document
instead — every RPC action (name, resource, `sortable`/`filterable`, inputs,
result type, and the second overload a supports-but-doesn't-require-pagination
read gains), every generated type (fields, optionality — including each
resource's `{Resource}Filter`), and every generated enum (its values —
including each `{Resource}SortField`). It's a separate task rather than a
`codegen` flag on purpose: the two have different lifecycles — you regenerate
Swift on every schema change, but you'd typically snapshot a contract only at
release tags, to diff "what shipped" against "what's about to ship".

```sh
# The documented CI path: the contract JSON is the file's only content.
mix ash_swift.contract --output contract.json

# Print to stdout instead — eyeball-only. This shares stdout with this task's
# own `mix compile` and any reader warnings (e.g. an unsupported attribute
# type), so don't pipe or parse this form; use --output for anything scripted.
mix ash_swift.contract
```

Note `--output` here takes a **file** path (the whole contract, one document);
`ash_swift.codegen --output` takes a **directory** (two Swift files land
inside it) — same flag name, different shape, because the two commands write
fundamentally different things.

The intended use is a **structural compatibility gate** in CI: fetch the
contract JSON at a prior shipped release (a git tag, a stored CI artifact, …)
and at the current revision, then diff the two documents to classify each
change —

- **additive**: a new optional field, a new action, a new enum value
- **breaking**: a removed action/field/enum value, a changed type, a newly
  required input

Diffing this document is far more robust than diffing the emitted Swift text,
which churns on formatting and naming details that carry no contract meaning.
Two runs against the same domains always produce byte-identical JSON, but
still compare the two documents **structurally, keyed by name** (decode each
and index its lists by `name`) rather than byte-for-byte or key-order-for-key-
order — this document's own key/array ordering is a promise only about two runs
of *this* `Jason` version, not a cross-version one. Exclude `ash_swift_version`
from the diff (it's metadata — which AshSwift build produced the document — not
contract content, and it changes on every release regardless of whether the
contract itself did); likewise exclude each action's `domain`/`resource_module`
(provenance breadcrumbs back to the Elixir module that produced the action —
they never reach the emitted Swift, so a server-side module rename would
otherwise be misclassified as breaking by a name-keyed structural diff). Assert
`contract_version` for **equality** before diffing anything else — a mismatch
means the document *shape* changed, which a diff written for the old shape
can't safely interpret.

See `AshSwift.Codegen.Contract`'s moduledoc for the exact document shape
(including what it deliberately does **not** capture — wire-only changes with
no compiled-shape footprint), and `AshSwift.Codegen.contract/1` for the
programmatic entry point if you want the document as an Elixir map (e.g. to
build the diff/classification step itself in Elixir rather than shelling out
to the Mix task).

### 5. Call your backend

```swift
import AshSwiftRuntime

let config = AshRpcConfig(
    baseURL: URL(string: "https://api.example.com")!,
    headers: ["Authorization": "Bearer \(token)"]
)
let rpc = AshRpc(client: AshRpcClient(config: config))

// A list/read action returns typed results; `fields` is required — select only the
// fields a screen needs. (There is no "select all": the backend rejects an empty
// selection, so omitting `fields` is a compile error, not a runtime failure.)
let todos: [Todo] = try await rpc.listTodos(fields: ["id", "title", "completed"])

for todo in todos {
    print(todo.title ?? "")
}

// A generic (:action-type) action: typed argument input, void/scalar/map return.
try await rpc.requestMagicLink(input: RequestMagicLinkInput(email: "me@example.com"))
```

Filtering and sorting are typed too. Each attribute on the generated
`{Resource}Filter` exposes only the operators its type supports, and sort fields
come from a generated enum — both are optional, so existing call sites are
unaffected:

```swift
var filter = TodoFilter()
filter.completed = EquatableOperators(eq: false)        // Bool: equality only
filter.priority = NullableEnumOperators(in: [.high, .medium])

let urgent: [Todo] = try await rpc.listTodos(
    filter: filter,
    sort: [SortField(.priority, .descending)],
    fields: ["id", "title", "priority"]
)
```

Compound predicates compose through the `and`/`or`/`not` combinators — each an
array of the same filter type, so they nest arbitrarily:

```swift
// completed == false AND (priority in [.high, .medium] OR score > 8)
var done = TodoFilter()
done.completed = EquatableOperators(eq: false)

var byPriority = TodoFilter()
byPriority.priority = NullableEnumOperators(in: [.high, .medium])

var byScore = TodoFilter()
byScore.score = NullableComparableOperators(greaterThan: 8)

var anyUrgent = TodoFilter()
anyUrgent.or = [byPriority, byScore]

var filter = TodoFilter()
filter.and = [done, anyUrgent]

let actionable: [Todo] = try await rpc.listTodos(filter: filter, fields: ["id", "title"])
```

Every selectable field on a generated model is `Optional` so that ad-hoc field
selection is safe — unselected fields decode as `nil` rather than failing to
decode. Backend errors surface as a thrown, typed `AshRpcError` you handle with
`do`/`catch`:

```swift
do {
    let video: Video = try await rpc.createVideo(input: input, fields: ["id"])
} catch let AshRpcError.server(errors) {
    // `type` is the stable code to branch on; `vars` carries the error's data,
    // so the UI can be specific instead of re-deriving the numbers itself.
    if let quota = errors.first(where: { $0.type == "video_quota_exceeded" }),
       case .number(let limit)? = quota.vars?["limit"] {
        show(title: quota.shortMessage, body: "You've used all \(Int(limit)) videos")
    }
}
```

An `AshRpcServerError` carries the whole shape your `AshTypescript.Rpc.Error`
implementation returns — `type`, `message`, `shortMessage`, `vars`, `fields`,
`path`, `details` — each optional, since which of them an error sets varies by
error class. Keys go through the backend's output field formatter like any other
response, so a multi-word `vars` key arrives camelCased (`max_length` →
`maxLength`).

#### Custom transport

The runtime's HTTP layer is a pluggable `Transport` protocol; the default is
URLSession-based. Supply your own to integrate a different networking stack (e.g.
Alamofire) without AshSwift forcing a dependency on you:

```swift
struct MyTransport: Transport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        // your networking stack here
    }
}

let client = AshRpcClient(config: config, transport: MyTransport())
```

## Development

This repo builds as both an Elixir/Mix package and a Swift SPM package.

```sh
# Elixir: codegen + unit tests
mix deps.get
mix test

# Swift: build and test the runtime
swift build
swift test
```

The test strategy asserts **observable behavior of codegen**: what source is
emitted (structural assertions), that regenerating any domain is deterministic
(byte-identical output), whether the generated Swift *compiles* against
`AshSwiftRuntime` (a `swift build` over generated output — type safety is the
product), and whether it decodes real backend JSON (a thin end-to-end wire-compat
test). Since the Reader/Emitter split (ADR-0010), the codegen IR seam is also
tested directly — the manifest reader's classification against the IR, and the
Ash→Swift `TypeMap` as a flat table. The RPC contract (`mix ash_swift.contract`)
has its own committed snapshot fixture
(`test/fixtures/contract/test_domain.json`) plus a golden cross-check that
diffs the contract against what `AshSwift.Codegen.Emitter` actually renders
for the same fixture domain, so the two can't drift apart unnoticed; after an
intentional contract change, regenerate the snapshot with
`MIX_ENV=test mix ash_swift.contract --output test/fixtures/contract/test_domain.json`.
The snapshot comparison itself deletes `ash_swift_version` from both the
freshly-built document and the decoded fixture before comparing — that field
is excluded metadata (see above), not contract content, so the test doesn't
couple to `mix.exs`'s package version.

## Design decisions

The architecture rests on a few fixed decisions:

- AshSwift is an Elixir/Mix Ash extension that emits Swift — not a standalone Swift tool.
- Where TypeScript and Swift diverge, idiomatic Swift wins over literal API fidelity.
- Reuses AshTypescript's RPC runtime, DSL, and endpoint unchanged.
- The generated client and its runtime have zero third-party dependencies.
- One repo is both the Mix package and the Swift package; generated output is committed.
- No Zod-equivalent runtime schema validation; `Codable` is the decode boundary.

Domain terminology lives in [`CONTEXT.md`](https://github.com/SBLabsCo/ash_swift/blob/main/CONTEXT.md).

## Contributing

1. Fork the repo and create a feature branch.
2. Make your change with tests on both sides as appropriate — `mix test` for
   codegen, `swift test` for the runtime.
3. Run `mix format`.
4. Open a pull request.

Issues and triage happen in [GitHub Issues](https://github.com/SBLabsCo/ash_swift/issues);
see [`docs/agents/`](https://github.com/SBLabsCo/ash_swift/tree/main/docs/agents) for how the issue tracker, triage labels, and
CI/AI automation are organized.

## Support

- **Bugs and feature requests:** [GitHub Issues](https://github.com/SBLabsCo/ash_swift/issues)
- **Roadmap and design rationale:** [`docs/prd/`](https://github.com/SBLabsCo/ash_swift/tree/main/docs/prd)

## License

Released under the MIT License. See [`LICENSE`](https://github.com/SBLabsCo/ash_swift/blob/main/LICENSE) for details.
