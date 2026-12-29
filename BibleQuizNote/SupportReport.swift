import SwiftUI
import UIKit

/// 설정의 「문제 제보하기」 — 안드로이드 SettingsReport.kt(ReportController)·SettingsScreen ReportCard. POST /api/report.
/// 비멱등 접수: 답을 확인하지 못한 제보는 같은 내용을 또 보내지 않게 잠그고 문의 내역에서 확인하게 한다.
struct UserReportReply: Decodable, Equatable {
    var ok: Bool?
    var userCode: String?
    /// 오류 제보 감사(12-10) — 로그인 회원의 kind bug, 하루 1번 +3000. 못 받았으면 0·없음
    var reward: Int?
}

/// 오류 제보 감사 문구 — 웹 components/talent-reward-copy.ts REPORT_REWARD_HINT·reportRewardLine 과 글자 그대로
enum ReportCopy {
    static let rewardHint = "로그인한 채 오류를 제보하면 감사의 뜻으로 3000 달란트를 드려요 (하루 1번)"
    static func rewardLine(_ amount: Int) -> String { "감사의 뜻으로 \(GroupDate.number(amount)) 달란트를 드렸어요 🎁" }
}

@MainActor
final class SupportReportModel: ObservableObject {
    static let kinds: [(String, String)] = [("bug", "오류가 나요"), ("content", "내용이 이상해요"), ("payment", "결제·구독 문의"),
                                            ("idea", "이런 기능이 있으면"), ("etc", "그 밖에")]
    static let unknown = "접수 여부를 확인하지 못했어요. 중복으로 보내기 전에 내 문의 내역을 확인해 주세요."

    @Published var kind = "bug"
    /// 고치기 시작하면 앞선 오류 문장을 걷는다(안드로이드 ReportController.message — error = null)
    @Published var message = "" { didSet { if message != oldValue, editable { error = nil } } }
    @Published private(set) var sending = false
    @Published private(set) var done: UserReportReply?
    @Published private(set) var error: String?
    @Published private(set) var uncertain = false
    private let api: ApiClient

    init(api: ApiClient = .shared) { self.api = api }

    var editable: Bool { !sending && !uncertain && done == nil }
    var canSend: Bool { editable && message.trimmingCharacters(in: .whitespacesAndNewlines).count >= 5 }

    static func clientHint() -> String {
        "iOS \(UIDevice.current.systemVersion) · 네이티브 앱 \(CommonApi.appVersion())"
    }

    func reset() {
        guard !sending else { return }
        kind = "bug"; message = ""; done = nil; error = nil; uncertain = false
    }

    func send() async {
        guard canSend else { return }
        sending = true; error = nil
        let result = await api.postJSON("/api/report", [
            "kind": kind, "message": message.trimmingCharacters(in: .whitespacesAndNewlines),
            "path": "/settings", "clientHint": Self.clientHint(),
        ])
        sending = false
        if case .ok(_, let data) = result, let r = ApiClient.decode(UserReportReply.self, data), r.ok == true {
            done = r; message = ""
        } else if case .http(let status, _) = result, status == 401 {
            reset(); error = "로그인 상태가 바뀌었어요. 계정을 확인하고 다시 작성해 주세요."
        } else if case .http(let status, _) = result, (400..<500).contains(status) {
            error = status == 429 ? "제보를 너무 자주 보냈어요. 잠시 후 다시 시도해 주세요." : "제보를 접수하지 못했어요. 내용을 확인하고 다시 시도해 주세요."
        } else {
            uncertain = true; error = Self.unknown
        }
    }
}

/// 접힌 줄 하나 — 펴면 종류·내용·보내기. 설정 목록(List) 안의 한 칸으로 쓴다.
/// List 한 칸 안의 단추는 모양을 정하지 않으면 칸 전체 누름에 함께 눌린다 — 단추마다 buttonStyle 을 붙인다.
struct SupportReportCard: View {
    @StateObject private var model = SupportReportModel()
    @State private var open = false
    @Environment(\.bqGo) private var go

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { open.toggle() } label: {
                HStack {
                    Text(bqCopy("✉️ 문제 제보하기 · 답변은 계정 화면에서 받아요")).font(Bq.display(17, relativeTo: .headline)).foregroundStyle(Bq.title)
                        .multilineTextAlignment(.leading)
                    Spacer()
                    Text(open ? "−" : "+").font(.title3).foregroundStyle(Bq.muted).accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "펼쳐짐" : "접힘")
            .accessibilityIdentifier("settings.report")
            if open { content }
        }
    }

    @ViewBuilder
    private var content: some View {
        Text("잘 안 되는 곳이나 이상한 내용을 알려주세요. 직접 읽고 고칩니다. 답변은 계정 화면의 ‘내 문의 내역 보기’에서 받아요.")
            .font(.body).foregroundStyle(Bq.muted)
        Button { go("/support") } label: {
            HStack(spacing: 12) {
                Text("로그인 수단을 잃으셨다면 로그인 없이도 되는 고객지원에서 접수해 주세요")
                    .font(.body).foregroundStyle(Bq.muted).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                GoPill()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(GoRowButtonStyle())
        if let done = model.done {
            Text("보내주셔서 고맙습니다 🌿 확인하고 고쳐 나갈게요.").font(.body)
            if let r = done.reward, r > 0 { Text(ReportCopy.rewardLine(r)).font(.body.bold()).foregroundStyle(Bq.accentStrong) }
            if let code = done.userCode { Text("회신이 필요하면 내 코드 \(code) 로 찾아 연락드려요.").font(.body).foregroundStyle(Bq.muted) }
            Button("하나 더 보내기") { model.reset() }.buttonStyle(SecondaryButtonStyle())
        } else {
            Picker("제보 종류", selection: $model.kind) {
                ForEach(SupportReportModel.kinds, id: \.0) { k, label in Text(label).tag(k) }
            }
            .pickerStyle(.menu)
            .tint(Bq.body)
            .disabled(!model.editable)
            if model.kind == "bug" { Text(ReportCopy.rewardHint).font(.footnote).foregroundStyle(Bq.muted) }
            TextField("어떤 화면에서 무엇이 잘못됐는지 적어주시면 큰 도움이 돼요.", text: $model.message, axis: .vertical)
                .lineLimit(4...10)
                .textFieldStyle(.roundedBorder)
                .disabled(!model.editable)
                .accessibilityLabel("제보 내용")
                .onChange(of: model.message) { v in if v.count > 1000 { model.message = String(v.prefix(1000)) } }
            HStack {
                Text(model.message.trimmingCharacters(in: .whitespacesAndNewlines).count < 5 ? "5자 이상 적어주세요" : "\(model.message.count)/1000")
                    .font(.footnote).foregroundStyle(Bq.muted)
                Spacer()
                Button(model.sending ? "보내는 중…" : "보내기") { Task { await model.send() } }
                    .buttonStyle(.borderedProminent).tint(Bq.accent)
                    .disabled(!model.canSend)
            }
            if let e = model.error { Text(e).font(.body).foregroundStyle(Bq.amberFg) }
            if model.uncertain {
                Button { go("/settings/reports") } label: {
                    HStack(spacing: 12) {
                        Text("내 문의 내역에서 접수 확인").font(.body).foregroundStyle(Bq.accentStrong).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        GoPill()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(GoRowButtonStyle())
                Button("새 제보 작성") { model.reset() }.buttonStyle(SecondaryButtonStyle())
            }
            Text("문의 처리에 필요한 계정·주문 정보와 기기 종류를 함께 보관합니다. 카드번호·비밀번호·주민등록번호는 적지 마세요.")
                .font(.footnote).foregroundStyle(Bq.muted)
        }
    }
}
