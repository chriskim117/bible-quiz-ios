import SwiftUI

// 홈 머리줄 바로 아래의 한 번 뜨는 상태 문장 — 안드로이드 HomeTopSection(HomeScreen.kt):
// 로그인하고 돌아온 직후 「{닉}님, 로그인했어요 🌿」 상자(웹 LoginLanding)와 초대 링크로 처음 온 사람의 「친구의 초대로 오셨네요 🐑」 상자(웹 InviteCatcher).
// 예전 iOS 는 로그인 화면 안 한 줄(「로그인했어요.」)과 전역 alert(초대)로 알렸다 — 2026-12-19 「iOS 는 안드와 같게」로 홈 상자로 옮겼다.

/// 로그인하고 돌아왔을 때의 안내 재료 — 서버 로그인 결과 경로(/?login=ok&moved=N&restored=1)를 읽는다(안드로이드 LoginLanding·HomeEntryRouting.loginLanding)
struct LoginLanding: Equatable {
    /// 옮긴 문제 기록 수 — 계약상 받지만 보이지 않는다(2026-12-14 사용자 결정)
    var moved: Int? = nil
    /// 탈퇴 취소(restored=1)
    var restored = false

    /// 안드로이드 LoginLanding.RESTORED 글자 그대로
    static let restoredLine = "탈퇴가 취소됐어요. 자동결제·알림은 꺼진 채라 필요하면 다시 켜 주세요."

    /// login=ok 일 때만 — 오류 경로(/login?error=…)·표식 없는 경로는 nil
    static func from(path: String) -> LoginLanding? {
        let comps = URLComponents(string: "https://x" + (path.hasPrefix("/") ? path : "/" + path))
        let q = Dictionary((comps?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        guard q["login"] == "ok" else { return nil }
        return LoginLanding(moved: parseMoved(q["moved"]), restored: q["restored"] == "1")
    }

    /// 웹 LoginLanding.parseMoved — 숫자 1~6자리의 양의 정수만
    static func parseMoved(_ raw: String?) -> Int? {
        guard let raw, raw.range(of: #"^\d{1,6}$"#, options: .regularExpression) != nil, let n = Int(raw), n > 0 else { return nil }
        return n
    }

    /// 상자 문장 — 닉네임 줄(첫 줄 굵게), 탈퇴 취소 줄
    func lines(nickname: String?) -> [String] {
        let blank = nickname?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
        var out = [blank ? "로그인했어요 🌿" : "\(nickname ?? "")님, 로그인했어요 🌿"]
        if restored { out.append(Self.restoredLine) }
        return out
    }
}

/// 홈 상자 두 개의 상태 — 로그인 교환(AuthModel)·초대 링크(RootView.open)가 채우고 홈이 그린다.
/// 한 번 보인 뒤 홈에 다시 돌아오면 걷는다(안드로이드는 그 홈 화면이 살아 있는 동안 남고, 새 홈에는 없다. iOS 홈은 탭이라 늘 살아 있다).
@MainActor
final class HomeLandingModel: ObservableObject {
    static let shared = HomeLandingModel()

    @Published private(set) var login: LoginLanding?
    @Published private(set) var inviteWelcomed = false
    @Published private(set) var inviteReward: Int?
    /// 상자가 처음 보인 때 — 그 뒤 홈에 돌아오면 걷는다
    private(set) var shownAt: Date?

    /// 보인 지 이만큼 지난 뒤의 돌아옴만 센다 — 로그인 화면에서 홈으로 돌아오는 순간(onAppear)과 상자가 그려지는 순간이 겹친다
    static let minShown: TimeInterval = 1

    var hasAny: Bool { login != nil || inviteWelcomed }

    /// 로그인 교환이 끝났다 — 로그인이 확인됐고(signedIn) 경로가 login=ok 일 때만(안드로이드: 표식은 /api/auth/me 확인 뒤에만 안내)
    func noteLogin(path: String, signedIn: Bool) {
        guard signedIn, let l = LoginLanding.from(path: path) else { return }
        login = l
        shownAt = nil
    }

    /// 초대 링크로 처음 왔다(POST /api/invite/claim welcomed=true)
    func noteInvite(reward: Int?) {
        inviteWelcomed = true
        inviteReward = reward
        shownAt = nil
    }

    /// 홈이 화면에 보이는가 — 로그인 화면이 홈 스택 위에 쌓인 동안 상자가 그려져도 「보였다」로 세지 않는다
    private(set) var homeVisible = false

    /// 홈이 (다시) 보인다 — 이미 보인 상자는 걷고, 보이기를 기다리던 상자는 지금 보인 것으로 센다
    func homeAppeared(now: Date = Date()) {
        homeVisible = true
        if let at = shownAt, now.timeIntervalSince(at) >= Self.minShown { clear(); return }
        if shownAt == nil, hasAny { shownAt = now }
    }

    /// 홈이 가려졌다(다른 탭·스택 위 화면)
    func homeDisappeared() { homeVisible = false }

    /// 홈이 보이는 동안 상자가 새로 그려졌다(초대 응답이 홈을 연 뒤에 왔다)
    func boxShown(now: Date = Date()) {
        if homeVisible, shownAt == nil, hasAny { shownAt = now }
    }

    /// 로그아웃 — 로그인 안내는 그 사람 것이다
    func signedOut() {
        login = nil
        if !hasAny { shownAt = nil }
    }

    func clear() {
        login = nil
        inviteWelcomed = false
        inviteReward = nil
        shownAt = nil
    }
}

/// 홈 머리줄 아래 상자 — 로그인 안내(sage 바탕, 첫 줄 굵게)와 초대 안내(호박색 BqNotice)
struct HomeLandingBoxes: View {
    @ObservedObject var model: HomeLandingModel
    let nickname: String?

    var body: some View {
        if model.hasAny {
            VStack(alignment: .leading, spacing: 12) {
                if let l = model.login {
                    // 웹 LoginLanding — rounded-2xl bg-sage-100 text-sage-800, 첫 줄 굵게
                    let lines = l.lines(nickname: nickname)
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                            Text(line).font(i == 0 ? .body.weight(.bold) : .body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .foregroundStyle(Bq.accentStrong)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("home.loginLanding")
                }
                if model.inviteWelcomed {
                    // 안드로이드 BqNotice — 둥근 12 호박색 상자
                    Text(InviteRef.homeNotice(reward: model.inviteReward))
                        .font(.body).foregroundStyle(Bq.amberFg)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Bq.amberBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityIdentifier("home.inviteWelcome")
                }
            }
            .onAppear { model.boxShown() }
        }
    }
}
