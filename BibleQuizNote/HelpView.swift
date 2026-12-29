import AVFoundation
import SwiftUI
import UIKit

// 앱 사용 정보(/help) — 안드로이드 Help.kt(웹 app/help/page.tsx·HelpIndex·NoticeBoard·HelpChat·BusinessInfoBody).
// 본문은 GET /api/help(웹과 같은 helpSections·businessRows), 공지는 /api/notice/board,
// 안내 챗봇은 /api/help/chat(규칙 기반 FAQ 매칭 — 앱 호스트는 LLM 을 태우지 않는다).
// 앱 호스트는 소비 전용 빌드라 서버가 구독 판매 문장과 cta 를 이미 뺀다 — 이 화면도 cta 를 그리지 않는다(앱 안 판매·웹 결제 링크 없음).

struct HelpCta: Decodable, Equatable { let label: String; let href: String }

struct HelpSection: Decodable, Equatable, Identifiable {
    let id: String
    var icon: String?
    let title: String
    var summary: String?
    var points: [String]?
    var cta: HelpCta?
}

struct BusinessRow: Decodable, Equatable {
    let label: String
    let value: String
    var href: String?
}

struct HelpReply: Decodable, Equatable {
    var consumptionOnly: Bool?
    var sections: [HelpSection]
    var business: [BusinessRow]
}

struct BoardNotice: Decodable, Equatable, Identifiable {
    let id: String
    var kind: String?
    let title: String
    var body: String?
    var linkUrl: String?
    var startsAt: String?
    var endsAt: String?
    var state: String?
}

struct NoticeBoardReply: Decodable { var notices: [BoardNotice] }

struct HelpChatReply: Decodable {
    var reply: String?
    var sectionId: String?
    var source: String?
}

enum HelpText {
    /// lib/notice.ts NOTICE_KIND_LABELS
    static let kindLabels = ["maintenance_planned": "점검 예정", "maintenance_now": "점검 중", "incident": "장애 안내", "info": "안내"]
    static var suggestions: [String] { ["양은 어떻게 늘어나요?", "닉네임을 바꾸고 싶어요", bqCopy("달란트는 어떻게 모아요?"), "물주기가 뭔가요?"] }

    /// 웹 pickBoardNotices — 제목 없는 항목은 버리고, 앱 밖 주소로 가는 링크는 싣지 않는다
    static func clean(_ list: [BoardNotice]) -> [BoardNotice] {
        list.filter { !$0.title.isEmpty }.map { n in
            var n = n
            if kindLabels[n.kind ?? ""] == nil { n.kind = "info" }
            if let u = n.linkUrl, !CommonRoute.isInternal(u) { n.linkUrl = nil }
            if !["active", "ended", "scheduled"].contains(n.state ?? "") { n.state = "ended" }
            return n
        }
    }

    /// 챗봇에는 최근 질문 셋만 보낸다(웹과 같다)
    static func lastQuestions(_ turns: [HelpTurn]) -> [String] {
        Array(turns.filter { $0.fromUser }.map(\.text).suffix(3))
    }

    /// iOS 판 문장 바꾸기 — 안드로이드 native-content/android-help-rules.json 과 같은 원문을 iPhone 사실로 바꾼다.
    /// 원문이 서버에서 바뀌면 규칙이 맞지 않아 원문이 그대로 보인다(지우지 않는다). replacement 가 nil 이면 그 줄을 뺀다.
    static let iosRules: [(sectionId: String, original: String, replacement: String?)] = [
        ("notify", "설정 > 알림에서 알림 받기를 켜면 돼요. 브라우저가 권한을 한 번 물어봐요.",
         "설정 > 알림에서 알림 받기를 켜면 돼요. 처음 켤 때 iPhone 이 알림 권한을 한 번 물어봐요."),
        ("notify", "아이폰은 홈 화면에 앱으로 추가해야 알림을 받을 수 있어요.", nil),
        ("notify", "알림이 안 오면 설정 > 알림에서 다시 켜보거나, 휴대폰 설정에서 이 사이트의 알림 권한을 확인해주세요.",
         "알림이 안 오면 앱의 설정 > 알림에서 다시 켜보거나, iPhone 설정 > 앱 > 성경 퀴즈 노트 > 알림에서 권한을 확인해 주세요."),
    ]

    /// 서버 도움말(앱 호스트는 소비 전용 판)의 「판매하지 않아요」 — lib/help-content.ts CONSUMPTION_OVERRIDES.premium 과 같은 글자.
    /// 안드로이드 Help.kt HELP_NOT_SOLD·helpForAltBilling 과 같은 방식: 앱 안 결제(App Store)가 켜졌을 때만 사실대로 바꾼다(2026-12-01).
    /// 서버 도움말에서 이 문장을 찾아 바꾼다(비교 전용) — bqCopy 로 감싸지 않는다
    static let notSold = "이 앱에서는 구독을 판매하지 않아요."
    static var soldInApp: String { bqCopy("앱에서 바로 구독할 수 있어요.") }
    static let soldInAppPoint = "앱에서 바로 구독할 수 있어요(설정 › 내 이용권). 결제와 해지는 App Store 에서 하고, 환불은 Apple 의 환불 절차를 따라요."

    static func adapt(_ help: HelpReply, appleIap: Bool = false) -> HelpReply {
        var out = help
        out.sections = help.sections.map { s in
            var s = s
            s.points = s.points?.compactMap { p in
                if appleIap, s.id == "premium", p.hasPrefix(notSold) { return soldInAppPoint }
                guard let rule = iosRules.first(where: { $0.sectionId == s.id && $0.original == p }) else { return p }
                return rule.replacement
            }
            if appleIap, s.id == "premium" { s.summary = s.summary?.replacingOccurrences(of: notSold, with: soldInApp) }
            // 앱 안에서 구독 결제로 가는 단추는 두지 않는다
            s.cta = nil
            return s
        }
        return out
    }

    /// 색인 아래 구독 길 상자 — 안드로이드 Help.kt: 앱 결제가 켜졌으면 구독 절 요약 + 구독하기(요약이 없으면 상자 없음), 꺼졌으면 안내 글 상자.
    /// 결제 여부를 아직 묻지 않았으면 그리지 않는다(깜빡임 없이)
    enum PathBox: Equatable { case subscribe(String), guide, none }
    static func pathBox(available: Bool, checked: Bool, summary: String?) -> PathBox {
        if available { return summary.map { .subscribe($0) } ?? .none }
        return checked ? .guide : .none
    }

    /// 구독 길 상자의 문장 — 구독 절(id premium)의 요약. 없거나 비면 nil(상자를 그리지 않는다)
    static func premiumPath(_ help: HelpReply) -> String? {
        guard let s = help.sections.first(where: { $0.id == "premium" })?.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }

    /// FAQ 답이면 그 절의 요약·요점을, 아니면 서버 문장을
    static func replyText(_ answer: HelpChatReply, sections: [HelpSection]) -> String? {
        if answer.source == "faq", let s = sections.first(where: { $0.id == answer.sectionId }) {
            return (["\(s.icon ?? "") \(s.title)", "", s.summary ?? "", ""] + (s.points ?? []).map { "· \($0)" }).joined(separator: "\n")
        }
        if let r = answer.reply?.trimmingCharacters(in: .whitespacesAndNewlines), !r.isEmpty { return r }
        return nil
    }
}

struct HelpTurn: Identifiable, Equatable {
    let id = UUID()
    let fromUser: Bool
    let text: String
}

@MainActor
final class HelpModel: ObservableObject {
    @Published private(set) var help: HelpReply?
    @Published private(set) var failed = false
    @Published private(set) var notices: [BoardNotice]?
    @Published private(set) var noticeFailed = false
    @Published private(set) var turns: [HelpTurn] = []
    @Published private(set) var asking = false
    private let api: ApiClient

    init(api: ApiClient = .shared) { self.api = api }

    func load() async {
        failed = false
        let api = self.api
        async let h = api.get("/api/help")
        async let n = api.get("/api/notice/board")
        async let iap = StoreApi.appleIapEnabled()
        let (hr, nr, iapOn) = await (h, n, iap)
        if case .ok(_, let data) = hr, let parsed = ApiClient.decode(HelpReply.self, data) {
            help = HelpText.adapt(parsed, appleIap: iapOn); failed = false
        } else if help == nil { failed = true }
        if case .ok(_, let data) = nr, let parsed = ApiClient.decode(NoticeBoardReply.self, data) {
            notices = HelpText.clean(parsed.notices); noticeFailed = false
        } else { noticeFailed = true }
    }

    func ask(_ question: String) async {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...300).contains(text.count), !asking, let help else { return }
        let next = Array((turns + [HelpTurn(fromUser: true, text: text)]).suffix(39))
        turns = next
        asking = true
        let result = await api.postJSON("/api/help/chat", ["questions": HelpText.lastQuestions(next)])
        var reply: String?
        switch result {
        case .ok(_, let data):
            reply = ApiClient.decode(HelpChatReply.self, data).flatMap { HelpText.replyText($0, sections: help.sections) }
        case .http(let status, _):
            reply = status == 429 ? "질문이 잠시 많았어요. 잠시 후 다시 보내 주세요." : nil
        case .network:
            reply = "연결이 잠시 끊겼어요. 다시 한 번 물어봐 주세요."
        }
        turns = next + [HelpTurn(fromUser: false, text: reply ?? "지금은 답을 드리기 어려워요. 잠시 후 다시 물어봐 주세요.")]
        asking = false
    }
}

struct HelpView: View {
    /// 내비게이션 줄 제목 — 「도움말·설정」의 사용법 칸으로 실릴 때만 바꾼다(기본은 예전 그대로 「앱 사용 정보」)
    var title = "앱 사용 정보"
    /// 「도움말·설정」에서 실릴 때 스크롤 맨 위에 얹는 두 칸 단추(내용과 함께 올라간다) — 그 밖에는 없다
    var header: AnyView? = nil
    @StateObject private var model = HelpModel()
    @State private var open: Set<String> = []
    @State private var input = ""
    @Environment(\.bqGo) private var go
    @Environment(\.openURL) private var openURL
    @ObservedObject private var subscribe = SubscribeAvailability.shared

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(spacing: 6) {
                        Text("앱 사용 정보").font(Bq.display(26, relativeTo: .title)).foregroundStyle(Bq.title)
                        // 두 칸 단추는 제목 바로 아래(12-24 밤 사용자 지시 — 제목이 맨 위)
                        if let header { header.padding(.vertical, 4) }
                        Text("찾는 기능을 누르면 그 설명으로 바로 가요.").font(.body).foregroundStyle(Bq.muted)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)

                    // 24초 소개 영상 — 웹 app/help/page.tsx·안드로이드 Help.kt 와 같은 자리(머리 바로 아래·색인 위).
                    // 안내를 못 불러왔으면(연결 없음) 영상도 못 받으니 자리를 비운다.
                    if !model.failed { HelpIntroVideoView() }

                    if let help = model.help {
                        index(help, proxy: proxy)
                        // 색인 아래 구독 길 하나 — 안드로이드 Help.kt HelpPathBox: 앱 안 결제가 켜졌으면 구독 절 요약 + 「구독하기」,
                        // 꺼졌으면(소비 전용) 같은 상자에 안내 글만(SubscribeWebGuide, 링크·단추 없음 — 2026-12-19 사용자 결정: 안드와 같게)
                        switch HelpText.pathBox(available: subscribe.available, checked: subscribe.checked, summary: HelpText.premiumPath(help)) {
                        case .subscribe(let summary):
                            VStack(spacing: 8) {
                                Text(summary).font(.body).multilineTextAlignment(.center)
                                SubscribeCta(from: "help")
                            }
                            .foregroundStyle(Bq.accentStrong)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .accessibilityIdentifier("help.premiumPath")
                        case .guide:
                            SubscribeWebGuide()
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, 16).padding(.vertical, 12)
                                .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .accessibilityIdentifier("help.premiumPath")
                        case .none:
                            EmptyView()
                        }
                        noticeFold
                        if model.noticeFailed {
                            Button("공지 다시 불러오기") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
                        }
                        ForEach(help.sections) { s in
                            fold(s.id, "\(s.icon ?? "") \(s.title)") {
                                if let summary = s.summary {
                                    Text(summary).font(.body).foregroundStyle(Bq.muted).padding(.top, 6)
                                }
                                Divider().padding(.top, 12)
                                VStack(alignment: .leading, spacing: 8) {
                                    ForEach(Array((s.points ?? []).enumerated()), id: \.offset) { _, p in
                                        HStack(alignment: .top, spacing: 8) {
                                            Circle().fill(Bq.muted).frame(width: 4, height: 4).padding(.top, 9)
                                            Text(p).font(.body).foregroundStyle(Bq.body).fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                                .padding(.top, 12)
                            }
                            .id(s.id)
                        }
                        fold("business", "🏢 서비스·사업자 정보") { business(help) }
                            .id("business")
                        chat(help)
                        humanPath
                    } else if model.failed {
                        Text("안내를 불러오지 못했어요.").font(.body)
                        Button("다시 시도") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
                        Button("오프라인 사용법 읽기") { go("/offline/help.html") }.font(.body).underline()
                    } else {
                        JesusLoadingView()
                    }
                    CopyrightFooter()
                }
                .padding(16)
            }
            .background(Bq.page.ignoresSafeArea())
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { if model.help == nil { await model.load() } }
        .refreshable { await model.load() }
    }

    private func index(_ help: HelpReply, proxy: ScrollViewProxy) -> some View {
        let items: [(String, String)] = [("notice", "📢 공지사항")] + help.sections.map { ($0.id, "\($0.icon ?? "") \($0.title)") } + [("business", "🏢 서비스·사업자 정보")]
        return VStack(alignment: .leading, spacing: 8) {
            Text("누르면 그 설명으로 가면서 펼쳐져요.").font(.body).foregroundStyle(Bq.muted)
            FlowLayout(spacing: 12, lineSpacing: 12) {
                ForEach(items, id: \.0) { id, label in
                    Button {
                        open.insert(id)
                        // 펼친 내용이 그려진 뒤에 옮긴다 — 같은 순간에 옮기면 펼치기만 하고 그 자리로 가지 않을 수 있다(12-23 안드 신고와 같은 증상 예방)
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 80_000_000)
                            withAnimation { proxy.scrollTo(id, anchor: .top) }
                        }
                    } label: {
                        Text(label).font(.body).foregroundStyle(Bq.body)
                            .padding(.horizontal, 12).frame(minHeight: 44)
                            .overlay(Capsule().stroke(Bq.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("기능 색인")
    }

    /// 색인에서 열 수 있는 접힘 — 제목 줄을 누르면 펴고 접는다, 오른쪽 「+」 는 펴면 ×
    private func fold<C: View>(_ id: String, _ title: String, @ViewBuilder content: () -> C) -> some View {
        let isOpen = open.contains(id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                if isOpen { open.remove(id) } else { open.insert(id) }
            } label: {
                HStack(spacing: 12) {
                    Text(title).font(Bq.display(17, relativeTo: .headline)).foregroundStyle(Bq.title)
                        .multilineTextAlignment(.leading)
                    Spacer()
                    Text("+").font(.title3).foregroundStyle(Bq.muted).rotationEffect(.degrees(isOpen ? 45 : 0))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(isOpen ? "펼쳐짐" : "접힘")
            if isOpen { content() }
        }
        .bqCard()
    }

    private var noticeFold: some View {
        let list = model.notices
        let active = list?.filter { $0.state == "active" }.count ?? 0
        return fold("notice", "📢 공지사항" + (active > 0 ? " · 진행 중 \(active)" : "")) {
            VStack(alignment: .leading, spacing: 12) {
                if let list {
                    if list.isEmpty {
                        Text(model.noticeFailed ? "공지를 불러오지 못했어요. 잠시 뒤 다시 열어 주세요." : bqCopy("아직 올라온 공지가 없어요."))
                            .font(.body).foregroundStyle(Bq.muted)
                    }
                    ForEach(list) { n in noticeRow(n) }
                } else {
                    Text(model.noticeFailed ? "공지를 불러오지 못했어요. 다시 불러와 주세요." : "공지를 불러오는 중이에요…")
                        .font(.body).foregroundStyle(Bq.muted)
                }
            }
            .padding(.top, 12)
        }
        .id("notice")
    }

    private func noticeRow(_ n: BoardNotice) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                badge(HelpText.kindLabels[n.kind ?? "info"] ?? "안내")
                if n.state == "active" { badge("진행 중") }
                Text(CommonDate.label(n.startsAt ?? "")).font(.footnote).foregroundStyle(Bq.muted)
            }
            Text(n.title).font(.body.weight(.bold)).foregroundStyle(Bq.title)
            if let body = n.body, !body.isEmpty { Text(body).font(.body).foregroundStyle(Bq.body) }
            if let u = n.linkUrl {
                Button("자세히 보기") { go(u) }.font(.body).underline()
            }
        }
        .padding(.top, 4)
    }

    private func badge(_ text: String) -> some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(Bq.accentStrong)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder
    private func business(_ help: HelpReply) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider().padding(.top, 8)
            Text(Copyright.notice).font(.body).foregroundStyle(Bq.muted)
            FlowLayout(spacing: 20, lineSpacing: 12) {
                ForEach(HelpLinks.footer, id: \.0) { href, label in
                    Button(label) { go(href) }.font(.body).foregroundStyle(Bq.muted).underline()
                }
            }
            Text("성경 퀴즈 노트").font(.body.weight(.bold)).foregroundStyle(Bq.muted)
            ForEach(Array(help.business.enumerated()), id: \.offset) { _, row in
                if let href = row.href, let url = URL(string: href) {
                    Button("\(row.label): \(row.value)") { openURL(url) }.font(.body).foregroundStyle(Bq.muted).underline()
                } else {
                    Text("\(row.label): \(row.value)").font(.body).foregroundStyle(Bq.muted).textSelection(.enabled)
                }
            }
        }
    }

    private func chat(_ help: HelpReply) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("더 물어 보실 것이 있나요?").font(Bq.display(19, relativeTo: .headline)).foregroundStyle(Bq.title)
                .frame(maxWidth: .infinity)
            Text("성경 퀴즈 노트 사용법을 물어보시면 안내해 드릴게요.").font(.body).foregroundStyle(Bq.muted)
                .multilineTextAlignment(.center).frame(maxWidth: .infinity)
            if model.turns.isEmpty {
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(HelpText.suggestions, id: \.self) { q in
                        Button(q) { Task { await model.ask(q) } }
                            .font(.callout).foregroundStyle(Bq.body)
                            .padding(.horizontal, 12).frame(minHeight: 40)
                            .background(Bq.softPanel, in: Capsule())
                            .disabled(model.asking)
                    }
                }
            }
            ForEach(model.turns) { t in
                HStack {
                    if t.fromUser { Spacer(minLength: 40) }
                    Text(t.text).font(.callout)
                        .foregroundStyle(t.fromUser ? Bq.onAccent : Bq.body)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(t.fromUser ? Bq.accent : Bq.softPanel, in: RoundedRectangle(cornerRadius: 16))
                        .textSelection(.enabled)
                    if !t.fromUser { Spacer(minLength: 40) }
                }
            }
            if model.asking { Text("답을 찾고 있어요…").font(.body).foregroundStyle(Bq.muted) }
            HStack(spacing: 8) {
                TextField("궁금한 사용법을 적어주세요", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .accessibilityLabel("사용법 질문")
                Button("보내기", action: send)
                    .buttonStyle(.borderedProminent).tint(Bq.accent)
                    .disabled(model.asking || input.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .bqCard()
    }

    private func send() {
        let q = input
        input = ""
        Task { await model.ask(q) }
    }

    @ViewBuilder private var humanPath: some View {
        VStack(spacing: 4) {
            Text("여기서 풀리지 않으면 사람에게 물어보세요").font(.body.weight(.bold))
            Button("고객지원으로 문의하기") { go("/support") }.font(.body).underline()
            Text("로그인하지 않아도 돼요").font(.footnote).foregroundStyle(Bq.muted)
            Button(bqCopy("설정 > 문제 제보하기")) { go("/settings") }.font(.body).underline()
            Text("답변은 계정 화면의 문의 내역에서 받아요").font(.footnote).foregroundStyle(Bq.muted)
            Text("직접 읽고 고칩니다.").font(.body).foregroundStyle(Bq.muted).padding(.top, 4)
        }
        .foregroundStyle(Bq.accentStrong)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        // 안드로이드 Help.kt 맨 아래 — 「퀴즈로 돌아가기」(첫 화면으로)
        Button("퀴즈로 돌아가기") { go("/") }
            .font(.body).foregroundStyle(Bq.muted).underline()
            .frame(maxWidth: .infinity).padding(.top, 14)
            .accessibilityIdentifier("help.backToQuiz")
    }
}

/// 도움말·사업자 정보·홈 꼬리말이 함께 쓰는 문서 링크. 도움말 「서비스·사업자 정보」 접힘은 안드로이드처럼 늘 이 다섯(APP_CONSUMPTION_ONLY),
/// 홈 꼬리말은 서버가 소비 전용이 아니라고 하면(consumptionOnly=false) 맨 앞에 「서비스·상품 및 가격 안내」를 더한다(안드로이드 BusinessFooter, 2026-12-19)
enum HelpLinks {
    static let footer: [(String, String)] = [
        ("/terms", "이용약관"), ("/privacy", "개인정보처리방침"), ("/refund-policy", "환불 정책"),
        ("/support", "고객지원"), ("/licenses", "오픈소스 라이선스"),
    ]
    static let products = ("/products", "서비스·상품 및 가격 안내")

    /// 홈 꼬리말의 링크 — 서버 값이 없으면(옛 서버) 소비 전용으로 본다(안드로이드 HelpReply.consumptionOnly 기본값 true)
    static func businessFooter(consumptionOnly: Bool?) -> [(String, String)] {
        (consumptionOnly ?? true) ? footer : [products] + footer
    }
}

/// 홈 맨 아래 사업자 정보(안드로이드 BusinessFooter) — 접지 않는다(찾아야 보이는 표기는 표기가 아니다).
/// /api/help 를 못 읽으면 안드로이드처럼 꼬리말 전체(저작권 줄 포함)를 그리지 않는다
struct HelpBusinessFooter: View {
    @State private var help: HelpReply?
    @Environment(\.bqGo) private var go
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 4) {
            if let h = help {
                CopyrightFooter()
                FlowLayout(spacing: 12, lineSpacing: 6) {
                    ForEach(HelpLinks.businessFooter(consumptionOnly: h.consumptionOnly), id: \.0) { href, label in
                        Button(label) { go(href) }.font(.footnote).foregroundStyle(Bq.muted).underline()
                    }
                }
                Text("성경 퀴즈 노트").font(.footnote.weight(.bold)).foregroundStyle(Bq.muted)
                ForEach(Array(h.business.enumerated()), id: \.offset) { _, row in
                    if let href = row.href, let url = URL(string: href) {
                        Button("\(row.label): \(row.value)") { openURL(url) }.font(.footnote).foregroundStyle(Bq.muted)
                    } else {
                        Text("\(row.label): \(row.value)").font(.footnote).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 16)
        .task {
            if help == nil, case .ok(_, let data) = await ApiClient.shared.get("/api/help") { help = ApiClient.decode(HelpReply.self, data) }
        }
    }
}


// MARK: - 소개 영상(사용자 지시 2026-11-28)

/// 웹 lib/help-video.ts·안드로이드 HelpIntroVideo.kt 와 같은 경로·문구(lib/help-video.android.test.ts 가 대조한다).
/// 앱 묶음에 넣지 않는다. 파일 이름에 내용 해시가 있어, 처음 한 번 받아 Caches/help-video/ 에 두고 그 로컬 파일을 재생한다
/// (이름이 같으면 다시 받지 않는다). 받기에 실패하면 원격 주소를 그대로 재생한다.
enum HelpIntroVideo {
    static let path = "/help/intro-cdee8ffa.mp4"
    static let poster = "/help/intro-poster-c62ef908.webp"
    static let caption = "24초로 보는 성경 퀴즈 노트"
    static let label = "성경 퀴즈 노트 24초 소개 영상"
    static let maxHeight: CGFloat = 420

    static func url(_ origin: URL) -> URL? { URL(string: origin.absoluteString.trimmingSuffix("/") + path) }
    static func posterURL(_ origin: URL) -> URL? { URL(string: origin.absoluteString.trimmingSuffix("/") + poster) }
    /// 받아 둔 파일 자리 — Caches/help-video/<파일 이름>. 이름이 곧 내용(해시)이라 있으면 그대로 쓴다
    static func cachedFile() -> URL? {
        guard let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("help-video", isDirectory: true) else { return nil }
        return dir.appendingPathComponent((path as NSString).lastPathComponent)
    }

    /// 로컬 사본이 있으면 그것, 없으면 받아서 두고 그것, 받기에 실패하면 원격 주소
    static func playableURL(origin: URL) async -> URL? {
        guard let remote = url(origin) else { return nil }
        guard let local = cachedFile() else { return remote }
        let fm = FileManager.default
        if fm.fileExists(atPath: local.path) { return local }
        do {
            let (tmp, response) = try await URLSession.shared.download(from: remote)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return remote }
            let dir = local.deletingLastPathComponent()
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            // 옛 해시 파일을 지운다 — 영상을 바꾼 앱 판이 처음 받을 때
            for old in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where old.lastPathComponent != local.lastPathComponent {
                try? fm.removeItem(at: old)
            }
            try? fm.removeItem(at: local)
            try fm.moveItem(at: tmp, to: local)
            return local
        } catch {
            return remote
        }
    }

    /// 「동작 줄이기」를 켰으면 저절로 틀지 않는다 — 포스터와 재생 표시만
    static func autoplay(reduceMotion: Bool) -> Bool { !reduceMotion }
}

private extension String {
    func trimmingSuffix(_ s: String) -> String { var t = self; while t.hasSuffix(s) { t.removeLast(s.count) }; return t }
}

/// 소리 없는 반복 재생기. AVAudioSession 은 **건드리지 않는다** — 영상에 소리 트랙이 없고 isMuted 라
/// 세션을 활성화하지 않으므로 배경음악·낭독이 끊기지 않는다.
@MainActor
final class HelpIntroVideoModel: ObservableObject {
    @Published var wanted = HelpIntroVideo.autoplay(reduceMotion: UIAccessibility.isReduceMotionEnabled)
    @Published private(set) var ready = false
    @Published private(set) var failed = false
    private(set) var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var statusObservation: NSKeyValueObservation?
    private var active = false

    /// 화면에 있고 앱이 앞에 있을 때만 참 — 둘 중 하나라도 거짓이면 멈춘다
    func setActive(_ value: Bool) { active = value; apply() }

    func toggle() {
        if failed { failed = false; release(); wanted = true } else { wanted.toggle() }
        apply()
    }

    private var loading = false

    private func apply() {
        guard active, wanted, !failed else { player?.pause(); return }
        if let p = player { p.play(); return }
        guard !loading else { return }
        loading = true
        Task { @MainActor in
            let url = await HelpIntroVideo.playableURL(origin: ApiClient.shared.origin)
            self.loading = false
            guard let url else { self.failed = true; return }
            guard self.player == nil else { self.apply(); return }
            let item = AVPlayerItem(url: url)
            let p = AVQueuePlayer()
            p.isMuted = true
            p.volume = 0
            p.preventsDisplaySleepDuringVideoPlayback = false
            self.looper = AVPlayerLooper(player: p, templateItem: item)
            self.statusObservation = p.observe(\.currentItem?.status, options: [.new]) { [weak self] player, _ in
                let status = player.currentItem?.status
                Task { @MainActor in
                    guard let self else { return }
                    if status == .readyToPlay { self.ready = true }
                    if status == .failed {
                        self.failed = true; self.ready = false; self.player?.pause()
                        // 받아 둔 사본이 깨졌으면 지운다 — 다시 누르면 새로 받는다
                        if url.isFileURL { try? FileManager.default.removeItem(at: url) }
                    }
                }
            }
            self.player = p
            // 받는 사이 화면을 떠났거나 멈췄으면 틀지 않는다
            self.apply()
        }
    }

    func release() {
        player?.pause()
        looper?.disableLooping()
        looper = nil
        statusObservation = nil
        player = nil
        ready = false
    }
}

/// AVPlayerLayer 만 얹은 보기 — 기본 컨트롤(VideoPlayer)은 이 짧은 소개에 과하고, 누르면 재생·멈춤이 바뀐다
private struct HelpPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer?
    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> LayerView {
        let v = LayerView()
        v.playerLayer.videoGravity = .resizeAspectFill
        v.playerLayer.player = player
        return v
    }
    func updateUIView(_ v: LayerView, context: Context) { v.playerLayer.player = player }
}

struct HelpIntroVideoView: View {
    @StateObject private var model = HelpIntroVideoModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var onScreen = false

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Bq.softPanel
                if !model.ready || model.failed {
                    // 채우기 그림은 칸보다 큰 크기를 알릴 수 있다 — 칸은 빈 색이 잡고 그림은 얹어 자른다(12-26 초장 화면 넘침과 같은 꼴)
                    Color.clear
                        .overlay {
                            AsyncImage(url: HelpIntroVideo.posterURL(ApiClient.shared.origin)) { img in
                                img.resizable().scaledToFill()
                            } placeholder: { Bq.softPanel }
                        }
                        .clipped()
                }
                if model.player != nil && !model.failed { HelpPlayerLayerView(player: model.player).opacity(model.ready ? 1 : 0) }
                if !model.wanted && !model.failed {
                    Image(systemName: "play.fill").font(.title).foregroundStyle(.white)
                        .frame(width: 64, height: 64).background(Color.black.opacity(0.35), in: Circle())
                        .accessibilityHidden(true)
                }
            }
            .aspectRatio(9.0 / 16.0, contentMode: .fit)
            .frame(maxHeight: HelpIntroVideo.maxHeight)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { model.toggle() }
            .accessibilityElement()
            .accessibilityLabel(HelpIntroVideo.label)
            .accessibilityValue(model.wanted ? "재생 중" : "멈춤")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.toggle() }
            Text(HelpIntroVideo.caption).font(.footnote).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .onAppear { onScreen = true; model.setActive(scenePhase == .active) }
        .onDisappear { onScreen = false; model.setActive(false); model.release() }
        .onChange(of: scenePhase) { p in model.setActive(onScreen && p == .active) }
    }
}
