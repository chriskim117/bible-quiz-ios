import SwiftUI

// 사용자 차단(2026-11-30, App Store 심사 1.2 — 사용자 글이 있으면 신고와 함께 악성 사용자 차단).
// 계약: docs/USER-BLOCK-DESIGN-20261130.md 「계약」 — POST /api/blocks {noteId}|{commentId} · GET /api/blocks · DELETE /api/blocks/{id}.
// 목록 거르기는 서버가 한다 — 앱은 차단에 성공하면 그 목록을 다시 읽기만 한다. 웹 VerseNotes·GroupBoard·BlockedUsers 와 같은 문구.

enum UserBlockText {
    static let button = "차단"
    static let confirmLabel = "차단하기"
    static let confirmNote = "이 사람을 차단할까요? 이 사람의 나눔이 더 이상 보이지 않아요. 상대에게 알리지 않고, 설정에서 언제든 풀 수 있어요."
    static let confirmGroup = "이 사람을 차단할까요? 이 사람의 글과 답이 더 이상 보이지 않아요. 상대에게 알리지 않고, 설정에서 언제든 풀 수 있어요."
    static let loginRequired = "차단하려면 로그인이 필요해요"
    static let failed = "차단하지 못했어요"
    static let done = "차단했어요. 설정 › 차단한 사용자에서 풀 수 있어요."
    static let groupLocalOnly = "차단하지 못해 이 기기에서만 가렸어요."
    static let groupOffline = "연결이 끊겨 이 기기에서만 가렸어요."
    /// 손님이 모임 글을 차단하려 할 때 — 안드로이드 GroupBoard.block(LOGIN + 이 문구)
    static let groupLoginLocalOnly = "차단하려면 로그인이 필요해요 — 지금은 이 기기에서만 가렸어요."
    /// 연결 끊김(안드로이드 UserBlocks.post Network)
    static let network = "연결을 확인한 뒤 다시 시도해 주세요."
    static let settingsTitle = "차단한 사용자"
    static let settingsBody = "차단한 사람의 나눔과 모임 글은 보이지 않아요. 상대에게는 알리지 않아요."
    static let empty = "차단한 사람이 없어요."
    static let unblock = "차단 풀기"
    static let unblockFailed = "차단을 풀지 못했어요. 잠시 뒤 다시 해 주세요."
}

/// 무엇을 보고 차단하는가 — 상대 회원 id 를 화면에 내지 않고 글에서 바로
enum UserBlockTarget: Equatable {
    case note(String)
    case comment(String)

    var body: [String: String] {
        switch self {
        case .note(let id): return ["noteId": id]
        case .comment(let id): return ["commentId": id]
        }
    }
}

enum UserBlockResult: Equatable {
    case blocked
    case loginRequired
    /// 서버 문구(SELF·NOT_FOUND·BLOCK_LIMIT 등) 또는 대체 문구
    case failed(String)
    case offline(String)
}

struct BlockedUser: Decodable, Equatable, Identifiable {
    let id: String
    let nickname: String
    var createdAt: String?
}

struct BlockedUsersReply: Decodable { var items: [BlockedUser]? }

/// 차단 요청 — 시험은 send 를 가짜로 바꾼다
struct UserBlockClient {
    var send: (_ method: String, _ path: String, _ body: [String: Any]?) async -> ApiResult

    static let live = UserBlockClient { method, path, body in await GroupApi.send(path, method: method, body: body) }

    func block(_ target: UserBlockTarget) async -> UserBlockResult {
        let r = await send("POST", "/api/blocks", target.body)
        switch r {
        case .ok: return UserBlockRules.okBody(r) ? .blocked : .failed(UserBlockText.failed)
        case .http(401, _): return .loginRequired
        case .http: return .failed(GroupApi.message(r, UserBlockText.failed))
        case .network(let m): return .offline(m)
        }
    }

    /// 목록 — 못 읽으면(손님 401·연결) nil
    func list() async -> [BlockedUser]? {
        GroupApi.decode(BlockedUsersReply.self, await send("GET", "/api/blocks", nil)).map { $0.items ?? [] }
    }

    func unblock(_ id: String) async -> Bool {
        GroupApi.isOk(await send("DELETE", "/api/blocks/\(GroupApi.enc(id))", nil))
    }
}

/// 누가 어디에 「차단」 단추를 보나 — 남의 글에만
enum UserBlockRules {
    static func canBlock(note: VerseNote) -> Bool { note.mine != true }
    static func canBlock(comment: GroupComment) -> Bool { comment.mine != true }
    /// 답에는 mine 이 없다 — 작성자 코드가 있고 내 회원 코드와 다를 때만(같으면 서버도 SELF 로 거절한다)
    static func canBlock(answerAuthor code: String?, myCode: String?) -> Bool {
        guard let code, !code.isEmpty else { return false }
        return code != myCode
    }

    /// 나눔 — 화면에 낼 (오류, 안내)
    static func noteOutcome(_ r: UserBlockResult) -> (error: String?, notice: String?) {
        switch r {
        case .blocked: return (nil, UserBlockText.done)
        case .loginRequired: return (UserBlockText.loginRequired, nil)
        case .failed(let m): return (m, nil)
        case .offline(let m): return (m, nil)
        }
    }

    /// 서버가 2xx 와 함께 {ok:true} 를 줬는가 — 안드로이드 UserBlocks.post 는 이것이 아니면 「차단하지 못했어요」
    static func okBody(_ r: ApiResult) -> Bool {
        guard case .ok(_, let data) = r,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return (obj["ok"] as? Bool) == true
    }

    /// 공유 게시판 — 안드로이드 GroupNewsController.block: 이 기기에서 가리지 않고 문구만(성공이면 다시 읽기)
    static func newsOutcome(_ r: UserBlockResult) -> (notice: String, reload: Bool) {
        switch r {
        case .blocked: return (UserBlockText.done, true)
        case .loginRequired: return (UserBlockText.loginRequired, false)
        case .failed(let m): return (m, false)
        case .offline: return (UserBlockText.network, false)
        }
    }

    /// 모임 — 실패하면 웹처럼 이 기기에서만 가린다(눈앞에서 치우기는 지킨다)
    static func groupOutcome(_ r: UserBlockResult) -> (notice: String, hideLocally: Bool, reload: Bool) {
        switch r {
        case .blocked: return (UserBlockText.done, false, true)
        case .loginRequired: return (UserBlockText.groupLoginLocalOnly, true, false)
        case .failed(let m): return (m == UserBlockText.failed ? UserBlockText.groupLocalOnly : m, true, false)
        case .offline: return (UserBlockText.groupOffline, true, false)
        }
    }
}

@MainActor
final class BlockedUsersModel: ObservableObject {
    @Published private(set) var items: [BlockedUser]?
    @Published private(set) var error: String?
    @Published private(set) var loaded = false
    @Published private(set) var busy: String?
    private let client: UserBlockClient

    init(client: UserBlockClient = .live) { self.client = client }

    func load() async {
        items = await client.list()
        loaded = true
    }

    func unblock(_ id: String) async {
        guard busy == nil else { return }
        busy = id; error = nil
        let ok = await client.unblock(id)
        busy = nil
        if ok { await load() } else { error = UserBlockText.unblockFailed }
    }
}

/// 설정 「차단한 사용자」 — 로그인했을 때만(손님은 차단할 수 없다)
struct BlockedUsersSection: View {
    @StateObject private var model = BlockedUsersModel()

    var body: some View {
        Section(UserBlockText.settingsTitle) {
            Text(UserBlockText.settingsBody).font(.body).foregroundStyle(Bq.muted)
            if let items = model.items {
                if items.isEmpty {
                    Text(UserBlockText.empty).font(.body).foregroundStyle(Bq.muted)
                } else {
                    ForEach(items) { it in
                        HStack {
                            Text(it.nickname).font(.body).foregroundStyle(Bq.body)
                            Spacer()
                            Button(UserBlockText.unblock) { Task { await model.unblock(it.id) } }
                                .font(.body.weight(.bold)).foregroundStyle(Bq.accentStrong)
                                .buttonStyle(.borderless)
                                .disabled(model.busy != nil)
                                .accessibilityLabel("\(it.nickname) \(UserBlockText.unblock)")
                        }
                        .frame(minHeight: 44)
                    }
                }
            } else if !model.loaded {
                ProgressView()
            } else {
                Text("목록을 불러오지 못했어요.").font(.body).foregroundStyle(Bq.muted)
                Button("다시 불러오기") { Task { await model.load() } }.buttonStyle(.borderless)
            }
            if let e = model.error { Text(e).font(.body).foregroundColor(Bq.bad) }
        }
        .task { await model.load() }
        .accessibilityIdentifier("settings.blockedUsers")
    }
}
