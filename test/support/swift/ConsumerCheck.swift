// "shouldPass" fixture (the AshTypescript test/ts/shouldPass analog): a
// hand-written consumer that must type-check against the generated client AND
// AshSwiftRuntime together. The codegen compile harness builds this alongside
// the generated files, so it proves the emitted surface is actually usable —
// not merely internally consistent.
//
// It is never executed; compiling it is the assertion.

import Foundation
import AshSwiftRuntime

enum ConsumerCheck {
    // Configure the client once: base URL + headers (e.g. an auth token).
    static func makeClient() -> AshRpcClient {
        let config = AshRpcConfig(
            baseURL: URL(string: "https://api.example.com")!,
            headers: ["Authorization": "Bearer token"]
        )
        return AshRpcClient(config: config, transport: URLSessionTransport())
    }

    // The generated `AshRpc` entry point exposes an async function per RPC
    // action. List actions take a required field selection list and return typed
    // arrays; other action types keep the simple void signature for M1.
    static func callActions() async throws {
        let rpc = AshRpc(client: makeClient())

        // List actions return a typed array; `fields` is required (issue #59):
        // the backend rejects an empty selection, so codegen omits the `= []`
        // default and a fields-less call is a compile error, not a runtime failure.
        let todos: [Todo] = try await rpc.listTodos(fields: ["id", "title"])
        let _ = todos

        // Nested relationship field selection: select fields on a related resource
        // in a single call. The todo.user property decodes from the inline JSON.
        let withUser: [Todo] = try await rpc.listTodos(fields: [
            "id", "title",
            .relationship("user", ["name", "email"])
        ])
        let _ = withUser

        // Typed sort: choose fields from the generated TodoSortField set and a
        // direction per field. The default direction is ascending. The compiler
        // rejects fields that aren't on the resource — type safety is the point.
        let sorted: [Todo] = try await rpc.listTodos(
            sort: [
                SortField(.title, .descending),
                SortField(.score, .ascendingNilsFirst),
                SortField(.dueAt),
            ],
            fields: ["id", "title"]
        )
        let _ = sorted

        // Sort composes with pagination on the paginated read variants.
        let pagedSorted: OffsetPage<Todo> = try await rpc.listTodosOffset(
            page: OffsetPageParams(limit: 20),
            sort: [SortField(.completed), SortField(.title, .descendingNilsLast)],
            fields: ["id", "title"]
        )
        let _ = pagedSorted

        // Optional pagination (issue #37): a list read that *supports* but does not
        // *require* pagination gets an overloaded paginated variant. Omitting `page`
        // resolves to the bare `[Todo]` overload (M1 behavior); passing `page`
        // resolves to the paginated overload returning `OffsetPage<Todo>`. The
        // return type is static at each call site — no `[Todo] | OffsetPage<Todo>`
        // union ever surfaces. filter + sort + page all compose on the overload.
        let optionalBare: [Todo] = try await rpc.listTodos(fields: ["id", "title"])
        let _ = optionalBare
        let optionalPaged: OffsetPage<Todo> = try await rpc.listTodos(
            page: OffsetPageParams(limit: 10, offset: 0),
            filter: { var f = TodoFilter(); f.completed = EquatableOperators(eq: true); return f }(),
            sort: [SortField(.title, .descending)],
            fields: ["id", "title"]
        )
        let _ = optionalPaged

        // The keyset branch of the same overload pair: offset? is off on this
        // action, so codegen picks keyset for the paginated variant.
        let optionalKeyset: KeysetPage<Todo> = try await rpc.listTodosKeysetOptional(
            page: KeysetPageParams(limit: 10),
            sort: [SortField(.title)],
            fields: ["id", "title"]
        )
        let _ = optionalKeyset

        // enable_sort?: false on this action drops the sort: parameter entirely,
        // so it isn't even offered here — calling it with one would not compile.
        let unsorted: [Todo] = try await rpc.listTodosNoSort(fields: ["id", "title"])
        let _ = unsorted

        // Get actions return a typed single record; id is the lookup key.
        let todo: Todo = try await rpc.getTodo(id: "some-uuid", fields: ["id", "title"])
        let _ = todo
        // findTodo uses not_found_error? false, so the return type is optional.
        let found: Todo? = try await rpc.findTodo(id: "some-uuid", fields: ["id", "title"])
        let _ = found

        // Pure get? reads (#91) take no lookup param: the action's own filter/args decide the record.
        let fetched: Todo = try await rpc.fetchTodo(fields: ["id", "title"])
        let _ = fetched
        let byTitle: Todo = try await rpc.fetchTodoByTitle(
            input: FetchTodoByTitleInput(title: "x"), fields: ["id"]
        )
        let _ = byTitle

        // create/update also select the fields to return on the created/updated record.
        let newTodo: Todo = try await rpc.createTodo(
            input: CreateTodoInput(title: "New Todo"), fields: ["id", "title"]
        )
        let _ = newTodo
        let updatedTodo: Todo = try await rpc.updateTodo(
            id: "some-uuid", input: UpdateTodoInput(title: "Updated"), fields: ["id", "title"]
        )
        let _ = updatedTodo
        try await rpc.destroyTodo(id: "some-uuid")

        let users: [User] = try await rpc.listUsers(fields: ["id", "email"])
        let _ = users
        let newUser: User = try await rpc.createUser(
            input: CreateUserInput(email: "test@example.com", name: "Test User"),
            fields: ["id", "email"]
        )
        let _ = newUser

        // Generic action with a *constrained* :map return (issue #70): the typed
        // manifest decodes into a generated `UploadStartResult` struct, so result
        // fields are compiler-checked rather than dug out of an untyped
        // [String: AshJSON]. The nested {:array, :map} field decodes element structs.
        // A field-selectable typed-record return carries a `fields:` selection the
        // RPC pipeline requires (issue #73) — including the nested relationship form.
        let manifest: UploadStartResult = try await rpc.uploadStart(
            input: UploadStartInput(filename: "clip.mov"),
            fields: ["videoId", .relationship("clips", ["clipId", "orderIndex", "uploadUrl", "studentNames"])]
        )
        let _: String = manifest.videoId             // required → non-optional
        let _: String? = manifest.caption            // nullable-default → optional
        let _: [String: AshJSON]? = manifest.metadata
        let _: String? = manifest.clips?.first?.uploadUrl
        let _: [String]? = manifest.clips?.first?.studentNames

        // Enum-typed generic-action fields and arguments (#182): each enum is a
        // generated `<Struct><Field>` Swift enum, so a switch over a required
        // field is exhaustive and arguments take typed cases, not strings.
        let guide: GuideResult = try await rpc.guide(
            input: GuideInput(level: .advanced, phases: [.pending, .default]),
            fields: ["status", "phase", "history", .relationship("cues", ["kind"])]
        )
        switch guide.status {
        case .none, .building, .ready: break
        }
        let _: GuideResultPhase? = guide.phase
        let _: [GuideResultHistory]? = guide.history
        let _: GuideResultCuesItemKind? = guide.cues?.first?.kind
        // A nested typed `:map` field is its own struct (#184), optional per allow_nil?.
        if let recap: GuideResultRecap = guide.recap {
            switch recap.status {
            case .none, .rebuilding, .ready: break
            }
            let _: Bool = recap.rebuilding
            let _: String = recap.lessonDay
            let _: String? = recap.playbackId
            let _: Int? = recap.durationMs
            let _: [GuideResultRecapChaptersItem] = recap.chapters
            let _: Int? = recap.chapters.first?.startMs
            let _: [Double] = recap.peaks
        }

        // A CRUD action's enum argument is typed the same way (#182).
        let reprioritized: Todo = try await rpc.reprioritizeTodo(
            id: "some-uuid", input: ReprioritizeTodoInput(urgency: .high), fields: ["id"]
        )
        let _ = reprioritized

        // Generic actions returning a resource (issue #56): optional when the
        // action allows nil, non-optional otherwise; `fields:` is required.
        let summary: Todo? = try await rpc.summarize(fields: ["id", "title"])
        let summaryRequired: Todo = try await rpc.summarizeRequired(fields: ["id"])
        _ = (summary, summaryRequired)
    }

    // Generated models are all-Optional Codable structs. Absent JSON keys
    // decode as nil rather than failing — safe for ad-hoc field selection.
    static func decodeModels() throws {
        let decoder = JSONDecoder()

        // All fields present; priority is null so it decodes as nil.
        let full = try decoder.decode(
            Todo.self,
            from: Data(#"{"id":"1","title":"Buy milk","completed":false,"priority":null,"userId":null}"#.utf8)
        )
        _ = full.id
        _ = full.title
        _ = full.completed

        // Enum field: backend sends "high" as the raw string; generated TodoPriority decodes it.
        let withPriority = try decoder.decode(
            Todo.self,
            from: Data(#"{"priority":"high"}"#.utf8)
        )
        // Exhaustive switch proves all three cases exist in the generated enum.
        if let p = withPriority.priority {
            switch p {
            case .low: break
            case .medium: break
            case .high: break
            }
        }

        // Enum with keyword-named cases: backend sends "case" and "default" as raw strings.
        // The generated TodoStatus uses backtick-escaped case names so Swift accepts them.
        let withStatus = try decoder.decode(
            Todo.self,
            from: Data(#"{"status":"case"}"#.utf8)
        )
        // Exhaustive switch over all TodoStatus cases — proves `case` and `default` compile.
        if let s = withStatus.status {
            switch s {
            case .active: break
            case .archived: break
            case .`case`: break
            case .`default`: break
            case .pending: break
            }
        }

        // Array attributes (issue #78): the server sends a JSON array, so the
        // generated property must be a Swift array. When it was a scalar `String?`
        // this decode threw typeMismatch — the failure the fix exists to prevent.
        let withArrays = try decoder.decode(
            Todo.self,
            from: Data(#"{"tags":["a","b"],"scores":[1,2],"labels":["red"],"nilTags":["a",null]}"#.utf8)
        )
        let _: [String]? = withArrays.tags
        let _: [Int]? = withArrays.scores
        let _: [TodoLabels]? = withArrays.labels
        // An array of optional elements is a distinct shape from an optional array.
        let _: [String?]? = withArrays.nilTags

        // Partial response: fields not selected decode as nil.
        let partial = try decoder.decode(Todo.self, from: Data(#"{"id":"1","title":"Test"}"#.utf8))
        _ = partial.completed  // nil — field absent from partial response

        // Empty object: every field is nil.
        _ = try decoder.decode(Todo.self, from: Data("{}".utf8))
        _ = try decoder.decode(User.self, from: Data("{}".utf8))

        // Nested relationship: todo.user decodes from an inline user object.
        let withUser = try decoder.decode(
            Todo.self,
            from: Data(#"{"id":"1","title":"Buy milk","user":{"name":"Alice","email":"alice@example.com"}}"#.utf8)
        )
        _ = withUser.user?.name  // "Alice"

        // Constrained :map return decodes via synthesized Decodable (issue #70):
        // required fields must be present, nullable/absent fields (caption, metadata)
        // decode as nil, and the nested {:array, :map} field decodes element structs.
        let uploadManifest = try decoder.decode(
            UploadStartResult.self,
            from: Data(
                #"{"videoId":"v1","clips":[{"clipId":"c1","orderIndex":0,"uploadUrl":"https://x/1","studentNames":["Ada"]}]}"#
                    .utf8)
        )
        let _: String = uploadManifest.videoId  // required — present
        _ = uploadManifest.caption  // nil — absent from response
        _ = uploadManifest.clips?.first?.clipId  // "c1"
        let _: [String]? = uploadManifest.clips?.first?.studentNames  // ["Ada"]

        // Array-of-scalar field in an Encodable array-of-map argument item (#172).
        let bulk = BulkCreateInput(rows: [BulkCreateRowsItem(label: "a", tags: ["x"], priority: nil)])
        _ = try JSONEncoder().encode(bulk)
    }

    // A custom Transport can be injected without depending on AshSwift's default.
    struct CustomTransport: Transport {
        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            let http = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(#"{"success":true,"data":[]}"#.utf8), http)
        }
    }

    static func customTransport() -> AshRpc {
        let config = AshRpcConfig(baseURL: URL(string: "https://api.example.com")!)
        return AshRpc(client: AshRpcClient(config: config, transport: CustomTransport()))
    }
}
