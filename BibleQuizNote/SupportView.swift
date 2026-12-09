import SwiftUI
import UIKit

// 고객지원(/support) — 안드로이드 Support.kt·SupportAccess.kt(웹 app/support/page.tsx·PublicSupport·GuestDataDelete).
// 문의 내역(/settings/reports) — 웹 app/settings/reports. 확인 코드는 기기·계정에 저장하지 않는다(웹과 같다) — 화면에서 복사해 보관하게 한다.

struct SupportLookup: Decodable, Equatable {
    var status: String?
    var statusLabel: String?
    var reply: String?
}

struct SupportLookupReply: Decodable { let report: SupportLookup }

struct SupportCreated: Decodable, Equatable {
    let id: String
    let code: String
    /// 서버 필드 이름은 where(답변을 볼 자리)
    var whereText: String?

    enum CodingKeys: String, CodingKey { case id, code, whereText = "where" }
}

struct MyReport: Decodable, Equatable, Identifiable {
    let id: String
    let kind: String
    var status: String?
    var message: String?
    var reply: String?
    var repliedAt: String?
    var createdAt: String?
}

struct MyReportsPage: Decodable, Equatable {
    var reports: [MyReport]
    var total: Int
    var page: Int
    var pageSize: Int

    var pageCount: Int { max(1, (total + pageSize - 1) / max(1, pageSize)) }
    /// 안드로이드 ReportsViewModel 의 응답 검사 — 모양이 어긋나면 받지 않는다
    var valid: Bool { page >= 0 && (1...100).contains(pageSize) && total >= reports.count && reports.count <= pageSize }
}

enum SupportText {
    static let kinds: [(String, String)] = [
        ("payment", "결제·환불"), ("recovery", "로그인·계정 복구"), ("deletion", "회원·개인정보 삭제 요청"),
        ("bug", "오류·불편"), ("content", "성경·퀴즈 내용"), ("idea", "기능 제안"), ("etc", "기타"),
    ]
    /// app/settings/reports KIND_LABELS
    static let reportKinds = ["bug": "오류", "content": "내용", "payment": "결제", "idea": "제안", "etc": "기타",
                              "recovery": "계정 복구", "deletion": "삭제 요청", "narration": "낭독 어색"]
    static let status = ["received": "접수", "in_progress": "처리 중", "resolved": "처리 완료"]
    /// lib/support-status.ts SUPPORT_NO_REPLY_YET
    static let noReplyYet = "아직 등록된 답변이 없어요. 답변이 등록되면 이 화면에서 같은 코드로 보실 수 있어요."
    static let unknownCreate = "접수 결과를 확인하지 못했습니다. 먼저 이 계정·기기의 문의 내역을 확인해 주세요. 새로 접수하려면 새 문의 작성을 눌러 주세요."
    static let unknownDelete = "삭제 결과를 확인하지 못했습니다. 연결을 확인하고 기록 상태를 다시 확인해 주세요."

    static func validCode(_ s: String) -> Bool { s.range(of: #"^[A-Za-z0-9_-]{43}$"#, options: .regularExpression) != nil }
    static func lookupText(_ r: SupportLookup) -> String {
        "처리 상태: \(r.statusLabel ?? r.status ?? "")\n\((r.reply?.isEmpty == false ? r.reply : nil) ?? noReplyYet)"
    }
    static func createdNotice(_ c: SupportCreated) -> String {
        "문의가 접수됐습니다. \(c.whereText ?? "")".trimmingCharacters(in: .whitespaces)
    }
}

@MainActor
final class SupportModel: ObservableObject {
    @Published var kind = "payment"
    @Published var order = ""
    @Published var message = ""
    @Published var consent = false
    @Published var code = ""
    @Published private(set) var issued = ""
    @Published private(set) var busy = false
    @Published private(set) var notice = ""
    @Published private(set) var reply = ""
    @Published private(set) var lookupNotice = ""
    /// 보냈는데 결과를 모른다 — 같은 문의를 또 보내지 않게 잠근다(비멱등 접수)
    @Published private(set) var uncertain = false
    @Published var deleteConfirm = false
    @Published private(set) var deleteNotice = ""
    private let api: ApiClient

    init(api: ApiClient = .shared) { self.api = api }

    var canSubmit: Bool { !busy && !uncertain && issued.isEmpty && consent && message.trimmingCharacters(in: .whitespacesAndNewlines).count >= 5 }

    func newRequest() {
        guard !busy else { return }
        kind = "payment"; order = ""; message = ""; consent = false; code = ""
        issued = ""; notice = ""; reply = ""; lookupNotice = ""; uncertain = false; deleteConfirm = false; deleteNotice = ""
    }

    func submit() async {
        guard canSubmit else { return }
        busy = true; notice = ""
        let result = await api.postJSON("/api/support", ["kind": kind, "message": String(message.prefix(1500)), "merchantUid": String(order.prefix(120)), "consent": consent])
        busy = false
        var created: SupportCreated?
        if case .ok(_, let data) = result, let c = ApiClient.decode(SupportCreated.self, data),
           !c.id.isEmpty, SupportText.validCode(c.code), c.whereText?.isEmpty == false { created = c }
        if let c = created {
            issued = c.code; code = c.code; notice = SupportText.createdNotice(c)
        } else if case .http(let status, _) = result, (400..<500).contains(status) {
            notice = CommonApi.message(result, "문의 내용을 확인하고 다시 시도해 주세요.")
        } else {
            uncertain = true; notice = SupportText.unknownCreate
        }
    }

    func lookup() async {
        guard !busy else { return }
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SupportText.validCode(c) else { reply = ""; lookupNotice = "문의 확인 코드를 확인해 주세요."; return }
        busy = true; reply = ""; lookupNotice = ""
        let result = await api.postJSON("/api/support", ["action": "lookup", "code": c])
        busy = false
        if case .ok(_, let data) = result, let r = ApiClient.decode(SupportLookupReply.self, data)?.report,
           r.status?.isEmpty == false, r.statusLabel?.isEmpty == false {
            reply = SupportText.lookupText(r)
        } else {
            lookupNotice = CommonApi.message(result, "조회하지 못했습니다. 연결을 확인하고 다시 시도해 주세요.")
            if case .network = result { lookupNotice = "조회하지 못했습니다. 연결을 확인하고 다시 시도해 주세요." }
        }
    }

    func deleteGuest() async {
        guard !busy, deleteConfirm else { return }
        busy = true; deleteNotice = ""
        let result = await CommonApi.deleteJSON("/api/guest-data", ["confirm": "DELETE_GUEST_DATA"], api: api)
        busy = false
        var ok = false
        if case .ok(_, let data) = result, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { ok = obj["ok"] as? Bool == true }
        if ok {
            newRequest()
            deleteNotice = "게스트 학습 기록을 지웠습니다. 문의·거래의 법정 보존 기록은 별도 보관됩니다."
        } else {
            deleteConfirm = false
            if case .http(let status, _) = result, (400..<500).contains(status) { deleteNotice = CommonApi.message(result, "삭제하지 못했습니다.") }
            else { deleteNotice = SupportText.unknownDelete }
        }
    }
}

struct SupportView: View {
    @StateObject private var model = SupportModel()
    @Environment(\.bqGo) private var go

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("성경 퀴즈 노트 고객지원").font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title)
                Text("로그인하지 못하거나 앱을 지웠어도 결제·환불·계정 복구·삭제를 요청할 수 있습니다.")
                Text("가입할 때 사용한 카카오, 구글 또는 Apple 로 먼저 로그인해 보세요. 연결해 둔 다른 로그인 수단이 있다면 같은 계정으로 돌아올 수 있습니다. 계정 이전·삭제는 소유 확인 후 처리하며 결제 영수증만으로 계정 소유권을 이전하지 않습니다.")
                link("내 계정 · 연결된 로그인 수단 · 회원탈퇴") { go("/login") }
                Text("접수하면 발급되는 확인 코드로 진행 상황을 볼 수 있습니다. 사람이 직접 확인해 답변하므로 운영시간에 따라 시간이 걸릴 수 있습니다.")
                link("이 계정·기기의 문의 내역 보기") { go("/settings/reports") }

                VStack(alignment: .leading, spacing: 4) {
                    Text("문의 종류")
                    Picker("문의 종류", selection: $model.kind) {
                        ForEach(SupportText.kinds, id: \.0) { k, label in Text(label).tag(k) }
                    }
                    .pickerStyle(.menu)
                    .tint(Bq.body)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .padding(.horizontal, 8)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.line, lineWidth: 1))
                    .disabled(model.busy)
                }
                field("주문번호 (선택)", text: $model.order)
                VStack(alignment: .leading, spacing: 4) {
                    Text("문의 내용")
                    TextField("결제일·금액·사용했던 로그인 수단 등 확인에 필요한 내용을 적어 주세요. 카드번호·비밀번호·인증번호는 적지 마세요.",
                              text: $model.message, axis: .vertical)
                        .lineLimit(5...12)
                        .padding(12)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.body.opacity(0.6), lineWidth: 1))
                        .disabled(model.busy)
                        .accessibilityLabel("문의 내용")
                        .onChange(of: model.message) { v in if v.count > 1500 { model.message = String(v.prefix(1500)) } }
                }
                Text("문의 내용·주문번호·처리 이력은 문의 및 분쟁 처리를 위해 3년간 보관합니다. 답변은 아래 확인 코드로 볼 수 있으며 이메일을 입력할 필요가 없습니다. 동의하지 않으면 온라인 문의를 접수할 수 없습니다.")
                Toggle("문의 처리와 위 정보 보관에 동의합니다.", isOn: $model.consent)
                    .tint(Bq.accent)
                    .disabled(model.busy)
                    .accessibilityIdentifier("support.consent")
                Button(model.busy ? "보내는 중…" : "문의 접수") { Task { await model.submit() } }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!model.canSubmit)
                    .accessibilityIdentifier("support.submit")
                if !model.notice.isEmpty { Text(model.notice) }
                if model.uncertain || !model.issued.isEmpty {
                    Button("새 문의 작성") { model.newRequest() }.buttonStyle(SecondaryButtonStyle()).disabled(model.busy)
                }
                if !model.issued.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("확인 코드를 복사해 안전한 곳에 보관하세요. 다른 사람에게 공유하지 마세요.")
                        Text(model.issued).font(.body.monospaced()).textSelection(.enabled)
                        Button("코드 복사") { UIPasteboard.general.string = model.issued }.buttonStyle(SecondaryButtonStyle())
                        Text("코드는 이 기기나 계정에 자동 저장되지 않습니다. 분실하면 다시 문의해야 합니다.")
                    }
                    .padding(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.body.opacity(0.6), lineWidth: 1))
                }
                Divider()
                field("문의 확인 코드", text: $model.code)
                Button("처리 상태·답변 확인") { Task { await model.lookup() } }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(model.busy || model.code.trimmingCharacters(in: .whitespaces).isEmpty)
                if !model.lookupNotice.isEmpty { Text(model.lookupNotice) }
                if !model.reply.isEmpty {
                    Text(model.reply).textSelection(.enabled).padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.body.opacity(0.6), lineWidth: 1))
                }
                Divider()
                Text("로그인하지 않고 이용한 이 기기의 퀴즈·정원·달란트·알림 기록을 삭제할 수 있습니다. 삭제 후 복구할 수 없습니다. 회원 기록은 내 계정에서 관리해 주세요.")
                if model.deleteConfirm {
                    Text("게스트 학습 기록을 모두 지울까요?")
                    HStack(spacing: 8) {
                        Button("삭제 확정") { Task { await model.deleteGuest() } }.buttonStyle(SecondaryButtonStyle()).disabled(model.busy)
                        Button("취소") { model.deleteConfirm = false }.disabled(model.busy).frame(minHeight: 44)
                    }
                } else {
                    Button("이 기기의 게스트 기록 지우기") { model.deleteConfirm = true }.buttonStyle(SecondaryButtonStyle()).disabled(model.busy)
                }
                if !model.deleteNotice.isEmpty { Text(model.deleteNotice) }
                Text("회원탈퇴 후 일반 서비스 데이터는 안내된 절차로 삭제됩니다. 법정 보존 거래·문의는 별도 보관합니다.")
                link("개인정보처리방침") { go("/privacy") }
            }
            .font(.body)
            .foregroundStyle(Bq.body)
            .padding(.horizontal, 20).padding(.vertical, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("고객지원")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func link(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).underline().foregroundStyle(Bq.body).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    private func field(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
            TextField(label, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Bq.body.opacity(0.6), lineWidth: 1))
                .disabled(model.busy)
        }
    }
}

@MainActor
final class SupportReportsModel: ObservableObject {
    @Published private(set) var data: MyReportsPage?
    @Published private(set) var failed = false
    private var page = 0
    private let api: ApiClient

    init(api: ApiClient = .shared) { self.api = api }

    func load(_ requested: Int? = nil) async {
        page = max(0, requested ?? page)
        failed = false
        if case .ok(_, let d) = await api.get("/api/report/mine?page=\(page)"),
           let r = ApiClient.decode(MyReportsPage.self, d), r.valid {
            data = r; page = r.page
        } else {
            data = nil; failed = true
        }
    }
}

/// 문의 내역 — 이 계정·기기로 보낸 제보와 답변(GET /api/report/mine). 답변이 보이는 쪽은 서버가 읽음으로 적는다.
struct SupportReportsView: View {
    @StateObject private var model = SupportReportsModel()
    @Environment(\.bqGo) private var go

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("문의 내역").font(Bq.display(24, relativeTo: .title)).foregroundStyle(Bq.title)
                Text("보내주신 제보와 답변이에요. 답변은 여기로 도착해요.").foregroundStyle(Bq.muted)
                if model.failed {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("문의 내역을 불러오지 못했어요. 연결을 확인하고 다시 시도해 주세요.")
                        Button("문의 내역 다시 불러오기") { Task { await model.load() } }.buttonStyle(SecondaryButtonStyle())
                    }
                    .bqCard()
                } else if let l = model.data {
                    if l.reports.isEmpty {
                        VStack(spacing: 6) {
                            Text("아직 보낸 문의가 없어요").foregroundStyle(Bq.title)
                            Text("잘 안 되는 곳이나 이상한 내용이 있으면 고객지원에서 알려주세요.").foregroundStyle(Bq.muted)
                            Button("문의 등록하기") { go("/support") }.buttonStyle(PrimaryButtonStyle()).padding(.top, 6)
                        }
                        .multilineTextAlignment(.center)
                        .bqCard()
                    } else {
                        Text("모두 \(l.total)건").foregroundStyle(Bq.muted)
                        ForEach(l.reports) { r in reportCard(r) }
                        if l.pageCount > 1 {
                            HStack {
                                Button("이전") { Task { await model.load(l.page - 1) } }.disabled(l.page <= 0)
                                Spacer()
                                Text("\(l.page + 1) / \(l.pageCount)").foregroundStyle(Bq.muted)
                                Spacer()
                                Button("다음") { Task { await model.load(l.page + 1) } }.disabled(l.page + 1 >= l.pageCount)
                            }
                            .frame(minHeight: 44)
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel("문의 내역 쪽 넘기기")
                        }
                    }
                } else {
                    Text("불러오는 중…").font(.footnote).foregroundStyle(Bq.muted).frame(maxWidth: .infinity)
                }
                // 안드로이드 ReportsScreen 맨 아래 — 「설정으로 돌아가기」
                Button(SettingsCopy.backToSettings) { go("/settings") }
                    .font(.body).foregroundStyle(Bq.muted).underline()
                    .frame(maxWidth: .infinity, minHeight: 44).padding(.top, 8)
                    .accessibilityIdentifier("reports.backToSettings")
            }
            .font(.body)
            .foregroundStyle(Bq.body)
            .padding(16)
        }
        .background(Bq.page.ignoresSafeArea())
        .navigationTitle("문의 내역")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .refreshable { await model.load() }
    }

    private func reportCard(_ r: MyReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(SupportText.reportKinds[r.kind] ?? r.kind).font(.body.weight(.bold)).foregroundStyle(Bq.accent)
                Spacer()
                Text("\(SupportText.status[r.status ?? ""] ?? "접수") · \(CommonDate.monthDay(r.createdAt ?? ""))").foregroundStyle(Bq.muted)
            }
            Text(r.message ?? "").font(.callout).textSelection(.enabled)
            if let reply = r.reply {
                VStack(alignment: .leading, spacing: 4) {
                    Text("답변" + (r.repliedAt.map { " · \(CommonDate.monthDay($0))" } ?? "")).font(.body.weight(.bold)).foregroundStyle(Bq.accent)
                    Text(reply).font(.callout).textSelection(.enabled)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16))
            } else {
                Text(r.status == "resolved" ? "처리가 완료됐어요" : "확인하고 답변드릴게요").foregroundStyle(Bq.muted)
            }
        }
        .bqCard()
    }
}
