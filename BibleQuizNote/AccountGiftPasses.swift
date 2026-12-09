import SwiftUI
import UIKit

// 「🎁 내 선물권」 — 안드로이드 NativeMyGiftPasses.kt(웹 components/MyGiftPasses) 이식(2026-12-09 G3, G2 넘김 ②).
// GET /api/vouchers?giftPage=n 의 giftPasses·giftPage·giftCounts — 내가 웹에서 산 선물권 코드의 조회와 받는 분께 보낼 링크 전달만.
// 넣지 않은 것(App Store 3.1.1·3.1.3): 선물권 사기·「구독 화면의 선물하기」(안드로이드도 뺐다)·가격 안내·외부 결제로 가는 링크.
// 받은 링크는 앱 안 /gift 화면(InviteGiftView)이 이미 받는다 — 여기서 새로 여는 등록 입구는 없다.

struct MyGiftPass: Decodable, Equatable, Identifiable {
    var code: String
    var days: Int
    var redeemed: Bool?
    var status: String?
    var redeemedAt: String?
    var expiresAt: String?
    var shareUrl: String?
    var id: String { code }
}

struct MyGiftPage: Decodable, Equatable {
    var page: Int = 0
    var pageCount: Int = 1
    var total: Int = 0
}

struct MyGiftCounts: Decodable, Equatable {
    var total: Int
    var redeemed: Int?
    var available: Int?
    var expired: Int?
    var revoked: Int?
}

struct MyGiftReply: Decodable, Equatable {
    var giftPasses: [MyGiftPass]?
    var giftPage: MyGiftPage?
    var giftCounts: MyGiftCounts?
}

/// 안드로이드 MyGiftText — 글자 그대로
enum MyGiftText {
    static let statusLabel = ["available": "전달 가능", "redeemed": "등록됨", "revoked": "취소", "expired": "기한 지남"]
    static let title = "🎁 내 선물권"
    static let empty = "아직 구매한 선물권이 없어요."
    /// iOS 는 선물권이 한 장이라도 있을 때만 칸을 보인다(2026-12-10) — 산 적 없는 사람(심사자 포함)에게 「구매한 선물권」을 말하면
    /// 「앱 밖에서 사는 것」을 가리키게 된다(App Store 3.1.1·3.1.3). 불러오는 중·실패도 숨긴다.
    static func visible(_ passes: [MyGiftPass]?) -> Bool { !(passes ?? []).isEmpty }
    static let failed = "선물권 목록을 불러오지 못했어요. "
    static let retry = "다시 시도"

    static func status(_ p: MyGiftPass) -> String {
        if let s = p.status, statusLabel[s] != nil { return s }
        return p.redeemed == true ? "redeemed" : "available"
    }

    /// 0 인 상태는 적지 않는다 — 취소가 없는 사람에게 「취소 0」 은 군더더기다
    static func summary(counts: MyGiftCounts?, page: MyGiftPage) -> String {
        var parts: [String] = []
        if let c = counts {
            let pairs: [(String, Int)] = [("등록", c.redeemed ?? 0), ("미등록", c.available ?? 0), ("기한 지남", c.expired ?? 0), ("취소", c.revoked ?? 0)]
            for (label, n) in pairs where n > 0 { parts.append("\(label) \(n)") }
        }
        let total: Int = counts?.total ?? page.total
        var line = "전체 \(total)장"
        if !parts.isEmpty { line += " · " + parts.joined(separator: " · ") }
        return line + " · 받는 분이 로그인해 등록하면 그 계정에 더해져요."
    }

    static func detail(_ p: MyGiftPass) -> String {
        let st = status(p)
        var tail = ""
        if st == "redeemed", let at = p.redeemedAt { tail = " · \(CommonDate.label(at)) 등록됨" }
        else if st == "available", let at = p.expiresAt { tail = " · \(CommonDate.label(at))까지 등록" }
        else if st == "expired", let at = p.expiresAt { tail = " · \(CommonDate.label(at)) 기한 지남" }
        return "\(p.days)일 구독" + tail
    }

    static func shareTitle(days: Int) -> String { "말씀 더 깊이 \(days)일 구독 선물" }
    static func shareText(_ url: String) -> String { "링크를 눌러 받으세요\n\(url)" }
    static let copied = "링크를 복사했어요. 받는 분께 붙여 넣어 보내 주세요."

    /// 전달 단추를 세우는가 — 아직 쓰지 않았고 https 링크가 있을 때만
    static func shareURL(_ p: MyGiftPass) -> URL? {
        guard status(p) == "available", let raw = p.shareUrl?.trimmingCharacters(in: .whitespaces), !raw.isEmpty,
              let url = URL(string: raw), url.scheme == "https" else { return nil }
        return url
    }

    /// 응답 해석 — giftPasses 칸이 배열이 아니면 빈 목록(안드로이드와 같다). 못 읽으면 nil
    static func parse(_ data: Data) -> (passes: [MyGiftPass], page: MyGiftPage, counts: MyGiftCounts?)? {
        guard let r = ApiClient.decode(MyGiftReply.self, data) else { return nil }
        let passes = r.giftPasses ?? []
        return (passes, r.giftPage ?? MyGiftPage(page: 0, pageCount: 1, total: passes.count), r.giftCounts)
    }
}

@MainActor
final class MyGiftPassesModel: ObservableObject {
    @Published private(set) var passes: [MyGiftPass]?
    @Published private(set) var failed = false
    @Published private(set) var page = MyGiftPage()
    @Published private(set) var counts: MyGiftCounts?
    private let api: ApiClient
    private var stamp = 0

    init(api: ApiClient = .shared) { self.api = api }

    func load(_ n: Int? = nil) async {
        stamp += 1
        let mine = stamp
        // 쪽을 넘길 때는 지금 목록을 둔 채 바꾼다. 실패 뒤 다시 시도는 「불러오는 중」 부터
        if failed { failed = false; passes = nil }
        let r = await api.get("/api/vouchers?giftPage=\(max(0, n ?? page.page))")
        guard mine == stamp else { return }
        if case .ok(_, let data) = r, let parsed = MyGiftText.parse(data) {
            passes = parsed.passes; page = parsed.page; counts = parsed.counts
        } else {
            failed = true; passes = nil
        }
    }
}

/// 계정 목록(List) 안의 한 칸
struct MyGiftPassesSection: View {
    @StateObject private var model = MyGiftPassesModel()
    @State private var message: String?

    var body: some View {
        Group {
            if MyGiftText.visible(model.passes) { content }
        }
        .task { await model.load(0) }
    }

    private var content: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(MyGiftText.title).font(Bq.display(17, relativeTo: .headline)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
                if model.failed {
                    HStack(spacing: 4) {
                        Text(MyGiftText.failed).foregroundStyle(Bq.amberFg)
                        Button(MyGiftText.retry) { Task { await model.load() } }.underline().foregroundStyle(Bq.amberFg).buttonStyle(.plain)
                    }
                    .font(.body)
                } else if let passes = model.passes {
                    if passes.isEmpty {
                        Text(MyGiftText.empty).font(.body).foregroundStyle(Bq.muted)
                    } else {
                        Text(MyGiftText.summary(counts: model.counts, page: model.page)).font(.body).foregroundStyle(Bq.muted)
                        ForEach(passes) { pass in
                            Divider()
                            row(pass)
                        }
                        GroupPager(page: model.page.page, pageCount: model.page.pageCount, label: "내 선물권", total: model.page.total, unit: "장") { n in
                            Task { await model.load(n) }
                        }
                    }
                } else {
                    Text("불러오는 중…").font(.body).foregroundStyle(Bq.muted)
                }
                if let message { Text(message).font(.body).foregroundStyle(Bq.accentStrong) }
            }
            .padding(.vertical, 4)
            .accessibilityIdentifier("account.giftPasses")
        }
    }

    private func row(_ pass: MyGiftPass) -> some View {
        let status = MyGiftText.status(pass)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(pass.code).font(.body.monospaced()).foregroundStyle(Bq.title).textSelection(.enabled)
                Spacer()
                Text(MyGiftText.statusLabel[status] ?? "").font(.body.weight(.bold))
                    .foregroundStyle(status == "available" ? Bq.accentStrong : Bq.muted)
                    .padding(.horizontal, 10).padding(.vertical, 2)
                    .background(Bq.softPanel, in: Capsule())
            }
            Text(MyGiftText.detail(pass)).font(.body).foregroundStyle(Bq.muted)
            if let url = MyGiftText.shareURL(pass) {
                HStack(spacing: 8) {
                    ShareLink(item: url, subject: Text(MyGiftText.shareTitle(days: pass.days)), message: Text("링크를 눌러 받으세요")) {
                        Text("공유").font(.callout.weight(.bold)).padding(.horizontal, 16).frame(minHeight: 44)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.line, lineWidth: 1))
                    }
                    Button {
                        UIPasteboard.general.string = url.absoluteString
                        message = MyGiftText.copied
                    } label: {
                        Text("링크 복사").font(.callout.weight(.bold)).padding(.horizontal, 16).frame(minHeight: 44)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.line, lineWidth: 1))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(Bq.accentStrong)
            }
        }
        .padding(.vertical, 6)
    }
}
