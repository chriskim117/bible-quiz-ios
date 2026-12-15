import SwiftUI
import UIKit

/// 공용 공유 — 「카카오톡」·「인스타 스토리」·「다른 앱」(안드로이드 ShareSheet.kt BqShare). 설계 §2·§3.
/// 키가 비었거나(기본) 그 앱이 없으면 고르는 창 없이 **지금 그대로의 기기 공유 시트**를 연다. 카카오가 실패해도 기기 공유로 떨어진다.
@MainActor
enum BqShare {
    static func channels(for req: BqShareRequest) -> [BqShareChannel] {
        ShareKit.channels(kakaoKey: BqShareConfig.kakaoKey, kakaoTalkReady: KakaoShareBridge.ready(key: BqShareConfig.kakaoKey),
                          metaAppId: BqShareConfig.metaAppId, instagramReady: instagramReady, hasStory: req.story != nil)
    }

    static var instagramReady: Bool {
        guard ShareKit.instagramURL(metaAppId: BqShareConfig.metaAppId) != nil, let probe = URL(string: "\(ShareKit.instagramScheme)://") else { return false }
        return UIApplication.shared.canOpenURL(probe)
    }

    static var origin: String { ApiClient.shared.origin.absoluteString }

    /// 스토리 카드 받기 — 회원 카드에는 내 초대 코드가 든다(private 응답). 디스크 캐시에 남기지 않는다(R2 P2-3, Api.swift 와 같은 규칙: urlCache=nil)
    static let storySession: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    static func label(_ ch: BqShareChannel) -> String {
        switch ch {
        case .kakao: return "카카오톡"
        case .instagramStory: return "인스타 스토리"
        case .system: return "다른 앱"
        }
    }

    static func systemItems(_ req: BqShareRequest) -> [Any] {
        switch req.item {
        case .url(let u): return [u]
        case .text(let t): return [t]
        }
    }

    static func sendKakao(_ req: BqShareRequest) async -> Bool {
        await KakaoShareBridge.send(ShareKit.kakaoSpec(req, allowedHosts: ShareKit.allowedHosts(origin: ApiClient.shared.origin)), key: BqShareConfig.kakaoKey)
    }

    /// 스토리 카드를 받아 붙여넣기 판에 올리고 인스타를 연다. 성공하면 링크 스티커 주소, 실패하면 nil
    static func sendStory(_ req: BqShareRequest) async -> String? {
        guard let open = ShareKit.instagramURL(metaAppId: BqShareConfig.metaAppId), let card = req.story else { return nil }
        var memberCode: String?
        if card == .member {
            if !AuthModel.shared.loaded { await AuthModel.shared.refresh(shared: true) }
            memberCode = AuthModel.shared.user?.userCode
        }
        guard let path = ShareKit.storyCardPath(card, memberCode: memberCode) else { return nil }
        let api = ApiClient.shared
        await api.ensureSession()
        var r = api.request(path, method: "GET")
        r.setValue("image/png", forHTTPHeaderField: "Accept")
        r.cachePolicy = .reloadIgnoringLocalCacheData
        guard let res = try? await storySession.data(for: r), let http = res.1 as? HTTPURLResponse else { return nil }
        let data = res.0
        guard http.statusCode == 200, !data.isEmpty, UIImage(data: data) != nil else { return nil }
        let short = http.value(forHTTPHeaderField: "x-bq-short-url")
        UIPasteboard.general.setItems(ShareKit.instagramPasteboardItems(png: data),
                                      options: [.expirationDate: Date().addingTimeInterval(ShareKit.pasteboardLifetime)])
        let ok = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            UIApplication.shared.open(open, options: [:]) { c.resume(returning: $0) }
        }
        return ok ? ShareKit.stickerUrl(shortUrl: short, fallback: req.url) : nil
    }
}

private enum BqSharePanel: Identifiable {
    case system(BqShareRequest)
    case tip(String)
    case storyFailed(BqShareRequest)

    var id: String {
        switch self {
        case .system(let r): return "s-\(r.id)"
        case .tip(let u): return "t-\(u)"
        case .storyFailed(let r): return "f-\(r.id)"
        }
    }
}

/// 공유를 받는 자리 — `request` 에 값을 넣으면 공유가 시작된다(시작하면 비운다)
private struct BqShareHost: ViewModifier {
    @Binding var request: BqShareRequest?
    @State private var choosing: BqShareRequest?
    @State private var panel: BqSharePanel?
    @State private var busy = false

    func body(content: Content) -> some View {
        content
            .onChange(of: request) { r in
                guard let r else { return }
                request = nil
                begin(r)
            }
            .confirmationDialog("어디로 보낼까요?", isPresented: Binding(get: { choosing != nil }, set: { if !$0 { choosing = nil } }),
                                titleVisibility: .visible, presenting: choosing) { r in
                ForEach(BqShare.channels(for: r), id: \.self) { ch in
                    Button(BqShare.label(ch)) { pick(ch, r) }
                }
                Button("닫기", role: .cancel) {}
            }
            .sheet(item: $panel) { p in
                switch p {
                case .system(let r): GroupShareSheet(items: BqShare.systemItems(r))
                case .tip(let url): BqStoryTipView(url: url) { panel = nil }
                case .storyFailed(let r):
                    BqStoryFailedView { panel = nil; later { panel = .system(r) } }
                }
            }
            .overlay {
                if busy {
                    ProgressView("스토리 카드 만드는 중…")
                        .padding(20)
                        .background(Bq.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(radius: 8)
                }
            }
    }

    private func begin(_ r: BqShareRequest) {
        let chs = BqShare.channels(for: r)
        if chs == [.system] { panel = .system(r) } else { choosing = r }
    }

    /// 고르는 창이 닫히는 애니메이션 뒤에 다음 창을 띄운다(겹치면 SwiftUI 가 둘째 창을 버린다)
    private func later(_ run: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: run)
    }

    private func pick(_ ch: BqShareChannel, _ r: BqShareRequest) {
        choosing = nil
        switch ch {
        case .system:
            later { panel = .system(r) }
        case .kakao:
            Task {
                if !(await BqShare.sendKakao(r)) { later { panel = .system(r) } }
            }
        case .instagramStory:
            busy = true
            Task {
                let sticker = await BqShare.sendStory(r)
                busy = false
                later { panel = sticker.map { .tip($0) } ?? .storyFailed(r) }
            }
        }
    }
}

/// 스토리에서 돌아오면 — 링크 스티커 안내 + 주소 복사
private struct BqStoryTipView: View {
    let url: String
    let close: () -> Void
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ShareKit.linkStickerTip).font(.body.weight(.bold)).foregroundStyle(Bq.title)
            Text(url).font(.footnote.monospaced()).foregroundStyle(Bq.body).textSelection(.enabled)
            Button(copied ? "복사했어요" : "주소 복사") { UIPasteboard.general.string = url; copied = true }
                .buttonStyle(PrimaryButtonStyle())
            Button("닫기", action: close).buttonStyle(SecondaryButtonStyle())
        }
        .padding(20)
        .presentationDetents([.medium])
        .accessibilityElement(children: .contain)
    }
}

private struct BqStoryFailedView: View {
    let other: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ShareKit.storyFailed).font(.body).foregroundStyle(Bq.body)
            Button("다른 앱", action: other).buttonStyle(PrimaryButtonStyle())
            Button("닫기") { dismiss() }.buttonStyle(SecondaryButtonStyle())
        }
        .padding(20)
        .presentationDetents([.medium])
    }
}

extension View {
    /// `.bqShareHost($shareRequest)` — 값을 넣으면 공용 공유가 열린다
    func bqShareHost(_ request: Binding<BqShareRequest?>) -> some View { modifier(BqShareHost(request: request)) }
}

/// 공유 단추 — 키가 없는 빌드(기본)는 **지금 쓰던 ShareLink 그대로**, 카카오·인스타 길이 있으면 고르는 창을 띄우는 단추
struct BqShareButton<Label: View>: View {
    let request: BqShareRequest
    @ViewBuilder let label: () -> Label
    @State private var pending: BqShareRequest?

    var body: some View {
        if BqShare.channels(for: request) == [.system] {
            switch request.item {
            case .url(let u): ShareLink(item: u, subject: Text(request.subject), message: request.message.map { Text($0) }, label: label)
            case .text(let t): ShareLink(item: t, subject: Text(request.subject), message: request.message.map { Text($0) }, label: label)
            }
        } else {
            Button { pending = request } label: { label() }
                .bqShareHost($pending)
        }
    }
}
