import SwiftUI

// 장식 공유(/decor-share/{token}) — 안드로이드 DecorShare.kt, 응답 GET /api/decor-shares/{token}(계약 decor-share.json).
// 이미지는 공유 당시 그림(…/image), 가입 연결은 POST …/join → 돌려준 경로(/garden 또는 /login)로 간다.

struct DecorShareInfo: Decodable, Equatable { let place: String; let placeName: String }
struct DecorJoinReply: Decodable { var next: String? = nil; var error: String? = nil }

enum DecorShareText {
    static let notFoundTitle = "찾으시는 페이지가 없어요"
    static let notFoundBody = "주소가 바뀌었거나 링크가 만료됐을 수 있어요."
    static let notFoundHome = "퀴즈로 돌아가기"
    static let retry = "다시 시도해 주세요."

    /** 서버가 돌려준 다음 경로 — 앱 안 경로만 따른다 */
    static func safeNext(_ next: String?) -> String? {
        guard let next, next.hasPrefix("/"), !next.hasPrefix("//") else { return nil }
        if next.contains("\\") || next.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) { return nil }
        return next
    }
}

@MainActor
final class DecorShareModel: ObservableObject {
    let token: String
    @Published var share: DecorShareInfo?
    @Published var missing = false
    @Published var failed = false
    @Published var busy = false
    @Published var error: String?
    @Published var imageKey = 0

    init(token: String) { self.token = token }

    func load() async {
        share = nil; missing = false; failed = false; error = nil
        guard DecorText.validToken(token) else { missing = true; return }
        let r = await GardenNet.get("/api/decor-shares/\(token)")
        if let r, r.ok, let v = r.decode(DecorShareInfo.self), ["meadow", "stones", "garden"].contains(v.place), !v.placeName.isEmpty {
            share = v
            imageKey += 1
        } else if r?.status == 404 {
            missing = true
        } else {
            failed = true
        }
    }

    /// 가입 연결 — 성공하면 갈 경로를 돌려준다
    func join() async -> String? {
        guard !busy, share != nil else { return nil }
        busy = true; error = nil
        let r = await GardenNet.post("/api/decor-shares/\(token)/join", [:])
        busy = false
        if let r, r.ok, let next = DecorShareText.safeNext(r.decode(DecorJoinReply.self)?.next) { return next }
        if r?.status == 404 { share = nil; missing = true; return nil }
        error = r?.decode(DecorJoinReply.self)?.error ?? DecorShareText.retry
        return nil
    }
}

struct DecorShareView: View {
    @StateObject private var model: DecorShareModel
    @Environment(\.gardenGo) private var go

    init(token: String) { _model = StateObject(wrappedValue: DecorShareModel(token: token)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if model.missing {
                    VStack(spacing: 16) {
                        Image(systemName: "leaf").font(.system(size: 48)).foregroundStyle(Bq.accent)
                        Text(DecorShareText.notFoundTitle).font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title)
                        Text(DecorShareText.notFoundBody).font(.body).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
                        Button(DecorShareText.notFoundHome) { go("/") }.buttonStyle(PrimaryButtonStyle())
                    }
                    .frame(maxWidth: .infinity, minHeight: 400)
                } else if model.failed {
                    VStack(spacing: 16) {
                        Text("공유를 불러오지 못했어요.").font(.body)
                        Button("다시 시도") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
                    }
                    .frame(maxWidth: .infinity, minHeight: 300)
                } else if let s = model.share {
                    Text(s.placeName).font(Bq.display(30, relativeTo: .largeTitle)).foregroundStyle(Bq.body).accessibilityAddTraits(.isHeader)
                    Text("친구가 직접 꾸민 모습이에요.").font(.body).foregroundStyle(Bq.body)
                    shareImage(s)
                    VStack(alignment: .leading, spacing: 12) {
                        GardenSolidButton(title: model.busy ? "연결 중…" : "나도 가입하고 말씀 정원 시작하기", enabled: !model.busy) {
                            Task { if let next = await model.join() { go(next) } }
                        }
                        if let e = model.error { Text(e).font(.body).foregroundStyle(Bq.body) }
                        Text("가입 후 무료로 말씀을 풀고 정원을 가꿔 보세요. 달란트 장식 꾸미기는 구독 회원 기능이에요. 새로 가입하면 초대한 친구의 초장에 함께 연결돼요.")
                            .font(.body).foregroundStyle(Bq.muted)
                    }
                    GardenTextLink(title: "먼저 무료 말씀 퀴즈 둘러보기") { go("/") }
                    Text("공유 당시 장식만 담은 이미지예요. 개인 말씀 기록과 친구 정보는 공개되지 않아요.").font(.body).foregroundStyle(Bq.muted)
                } else {
                    Text("불러오는 중…").font(.body).foregroundStyle(Bq.muted)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 24)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("꾸민 모습")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    private func shareImage(_ s: DecorShareInfo) -> some View {
        AsyncImage(url: URL(string: ApiClient.shared.origin.absoluteString + "/api/decor-shares/\(model.token)/image")) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
            } else if phase.error != nil {
                VStack(spacing: 8) {
                    Text("공유 이미지를 불러오지 못했어요.").font(.body)
                    Button("이미지 다시 불러오기") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
                }
            } else {
                Bq.softPanel
            }
        }
        .id(model.imageKey)
        .aspectRatio(1200 / 675, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityLabel("\(s.placeName)에 놓은 장식")
    }
}
