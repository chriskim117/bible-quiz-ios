import SwiftUI

/// 번역본 나란히 읽기 고르기 — 안드로이드 NativeEditionPicker.kt·NativeEditionPickerUi.kt.
/// 장 읽기 화면에 `CommonEditionPicker(bookId:chapter:onOpen:)` 로 붙인다. 들어올 때마다 서버 스위치(parallel)와
/// 그 장의 사용 허락 번역본 목록(GET /api/native/bible/parallel/editions)을 새로 읽는다 — 디스크에 두지 않고, 허락을 짐작하지 않는다.
/// 고르면 [onOpen] 에 대조 읽기 경로(`/bible/parallel?editionId=…&bookId=…&chapter=…`, API 는 앞에 /api 를 붙인 것)를 준다.
struct LicensedEdition: Decodable, Equatable, Identifiable {
    let id: String
    let translation: String
    var label: String?
}

struct LicensedEditionReply: Decodable, Equatable {
    let bookId: Int
    let chapter: Int
    let editions: [LicensedEdition]

    /// 안드로이드와 같은 응답 검사 — 장이 맞고, id 가 비지 않고 100자 이하·겹치지 않으며, 번역 이름이 있다
    func valid(bookId b: Int, chapter c: Int) -> Bool {
        bookId == b && chapter == c
            && editions.allSatisfy { !$0.id.isEmpty && $0.id.count <= 100 && !$0.translation.isEmpty }
            && Set(editions.map(\.id)).count == editions.count
    }
}

enum EditionPickerPhase: Equatable { case hidden, checking, loading, ready([LicensedEdition]), error(String) }

enum CommonEditionPaths {
    static func editions(bookId: Int, chapter: Int) -> String { "/api/native/bible/parallel/editions?bookId=\(bookId)&chapter=\(chapter)" }

    /// 안드로이드 NativeContentRules.parallelPath 에서 /api 를 뗀 화면 경로
    static func parallel(editionId: String, bookId: Int, chapter: Int) -> String? {
        guard !editionId.isEmpty, editionId.count <= 100, (1...66).contains(bookId), (1...150).contains(chapter) else { return nil }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        let enc = editionId.addingPercentEncoding(withAllowedCharacters: allowed) ?? editionId
        return "/bible/parallel?editionId=\(enc)&bookId=\(bookId)&chapter=\(chapter)"
    }
}

@MainActor
final class CommonEditionPickerModel: ObservableObject {
    @Published private(set) var phase: EditionPickerPhase = .hidden
    private let api: ApiClient
    private var generation = 0

    init(api: ApiClient = .shared) { self.api = api }

    func hide() { generation += 1; phase = .hidden }

    func show(bookId: Int, chapter: Int) async {
        generation += 1
        let ticket = generation
        guard (1...66).contains(bookId), (1...150).contains(chapter) else { phase = .hidden; return }
        phase = .checking
        await FeatureFlags.shared.refresh(force: true)
        guard ticket == generation else { return }
        if !FeatureFlags.shared.loaded || FeatureFlags.shared.failed {
            phase = .error("번역본 이용 가능 여부를 확인하지 못했어요."); return
        }
        guard FeatureFlags.shared.isOn("parallel") else { phase = .hidden; return }
        phase = .loading
        let result = await api.get(CommonEditionPaths.editions(bookId: bookId, chapter: chapter))
        guard ticket == generation else { return }
        if case .http(404, _) = result { phase = .hidden; return }
        if case .ok(_, let data) = result, let r = ApiClient.decode(LicensedEditionReply.self, data), r.valid(bookId: bookId, chapter: chapter) {
            phase = .ready(r.editions)
        } else {
            phase = .error("번역본 목록을 불러오지 못했어요. 연결을 확인하고 다시 시도해 주세요.")
        }
    }
}

struct CommonEditionPicker: View {
    let bookId: Int
    let chapter: Int
    let onOpen: (String) -> Void
    @StateObject private var model = CommonEditionPickerModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Color.clear.frame(height: 0)
                .task(id: "\(bookId)-\(chapter)-\(scenePhase == .active)") {
                    if scenePhase == .active { await model.show(bookId: bookId, chapter: chapter) } else { model.hide() }
                }
            switch model.phase {
            case .hidden, .checking:
                EmptyView()
            case .loading:
                title
                Text("번역본 목록을 확인하고 있어요.").font(.body)
            case .error(let message):
                title
                Text(message).font(.body)
                Button("번역본 목록 다시 확인") { Task { await model.show(bookId: bookId, chapter: chapter) } }
                    .frame(minHeight: 44)
            case .ready(let editions):
                title
                if editions.isEmpty {
                    Text(bqCopy("이 장에서 나란히 읽을 수 있는 번역본이 아직 없어요.")).font(.body)
                } else {
                    FlowLayout(spacing: 8, lineSpacing: 4) {
                        ForEach(editions) { e in
                            Button("\(e.translation) 나란히 읽기") {
                                if let p = CommonEditionPaths.parallel(editionId: e.id, bookId: bookId, chapter: chapter) { onOpen(p) }
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                        }
                    }
                }
            }
        }
        .foregroundStyle(Bq.body)
    }

    private var title: some View {
        Text("번역본 나란히 읽기").font(.headline).accessibilityAddTraits(.isHeader).padding(.top, 8)
    }
}
