import AuthenticationServices
import SwiftUI

/// 설정 탭의 계정 칸 — 손님이면 로그인 단추(Apple 이 켜졌을 때만 셋 다), 로그인했으면 회원 정보·로그아웃·탈퇴.
struct AccountSection: View {
    @ObservedObject var auth: AuthModel
    @State private var showWithdraw = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Section("계정") {
            if let user = auth.user {
                VStack(alignment: .leading, spacing: 4) {
                    Text(user.nickname ?? "회원").font(.headline).foregroundStyle(Bq.title)
                    if let code = user.userCode {
                        Text("회원코드 \(code)").font(.footnote).foregroundStyle(Bq.muted).textSelection(.enabled)
                    }
                    Text("로그인 수단: \(providerNames(user.providers))").font(.footnote).foregroundStyle(Bq.muted)
                }
                .accessibilityElement(children: .combine)
                Button {
                    Task { await auth.logout() }
                } label: {
                    Text(auth.busy == "logout" ? "로그아웃 중…" : "로그아웃").foregroundStyle(Bq.body)
                }
                .disabled(auth.busy != nil)
                Button(role: .destructive) { showWithdraw = true } label: { Text("회원탈퇴") }
                    .disabled(auth.busy != nil)
                    .accessibilityIdentifier("account.withdraw")
            } else if auth.loginAvailable {
                VStack(alignment: .leading, spacing: 10) {
                    Text("로그인하면 푼 기록이 계정에 보관돼요.").font(.callout).foregroundStyle(Bq.body)
                    SignInWithAppleButton(.continue, onRequest: auth.prepareApple) { result in
                        Task { await auth.finishApple(result) }
                    }
                    .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
                    .frame(height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .disabled(auth.busy != nil)
                    .task { await auth.fetchAppleNonce() } // 서버 nonce 를 미리 받는다(onRequest 는 동기)
                    providerButton("카카오로 계속하기", provider: "kakao", bg: Bq.rgb(0xFEE500), fg: Bq.rgb(0x191919))
                    providerButton("구글로 계속하기", provider: "google", bg: Bq.card, fg: Bq.body, border: true)
                    Text("계속하면 이용약관과 개인정보처리방침에 동의하는 것으로 봐요. 이름·이메일은 받지 않아요.")
                        .font(.footnote).foregroundStyle(Bq.muted)
                    Text(AuthModel.oneDeviceNotice).font(.footnote).foregroundStyle(Bq.muted)
                }
                .padding(.vertical, 4)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("손님으로 이용 중").foregroundStyle(Bq.body)
                    Text(auth.loaded ? "기록은 이 기기에 묶여 있어요. 아이폰 로그인은 준비 중이에요." : "로그인 상태를 확인하고 있어요.")
                        .font(.footnote).foregroundStyle(Bq.muted)
                }
            }
            if let m = auth.message {
                Text(m).font(.footnote).foregroundStyle(Bq.accentStrong).accessibilityIdentifier("account.message")
            }
            // 제보 답변은 문의 내역으로 온다(안드로이드 계정 화면의 「내 문의 내역 보기」), 로그인 없이 되는 길은 고객지원
            NavigationLink(value: CommonRoute.reports) { Text("내 문의 내역 보기").foregroundStyle(Bq.body) }
                .accessibilityIdentifier("account.reports")
            NavigationLink(value: CommonRoute.support) { Text("고객지원").foregroundStyle(Bq.body) }
        }
        .sheet(isPresented: $showWithdraw) { WithdrawView(auth: auth) }
    }

    private func providerNames(_ p: MeResponse.Providers?) -> String {
        var names: [String] = []
        if p?.apple == true { names.append("Apple") }
        if p?.kakao == true { names.append("카카오") }
        if p?.google == true { names.append("구글") }
        return names.isEmpty ? "-" : names.joined(separator: " · ")
    }

    private func providerButton(_ title: String, provider: String, bg: Color, fg: Color, border: Bool = false) -> some View {
        Button { auth.start(provider: provider) } label: {
            Text(auth.busy == provider ? "확인하고 있어요…" : title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(fg)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(bg, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(border ? Bq.line : .clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(auth.busy != nil)
    }
}

/// 회원탈퇴 — 이유(선택)·한 줄 의견 → 한 번 더 확인 → POST /api/auth/delete. 서버가 만든 안내 문장(deletion)을 그대로 보인다.
struct WithdrawView: View {
    @ObservedObject var auth: AuthModel
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String> = []
    @State private var detail = ""
    @State private var confirm = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("탈퇴를 신청하면 30일 뒤 계정과 기록이 지워져요. 그 전에 다시 로그인하면 되살릴 수 있어요.")
                        .foregroundStyle(Bq.body)
                    ForEach(auth.me?.deletion ?? [], id: \.self) { line in
                        Text(line).font(.callout).foregroundStyle(Bq.amberFg)
                    }
                }
                Section("떠나시는 이유(선택)") {
                    ForEach(AuthModel.withdrawReasons, id: \.0) { key, label in
                        Button {
                            if picked.contains(key) { picked.remove(key) } else { picked.insert(key) }
                        } label: {
                            HStack {
                                Text(label).foregroundStyle(Bq.body)
                                Spacer()
                                if picked.contains(key) { Image(systemName: "checkmark").foregroundStyle(Bq.accent) }
                            }
                        }
                    }
                    TextField("더 하고 싶은 말(선택, 500자)", text: $detail, axis: .vertical)
                        .lineLimit(2...5)
                }
                Section {
                    Button(role: .destructive) { confirm = true } label: {
                        Text(auth.busy == "delete" ? "신청하고 있어요…" : "탈퇴 신청").frame(maxWidth: .infinity)
                    }
                    .disabled(auth.busy != nil)
                }
            }
            .navigationTitle("회원탈퇴")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
            .confirmationDialog("정말 탈퇴를 신청할까요?", isPresented: $confirm, titleVisibility: .visible) {
                Button("탈퇴 신청", role: .destructive) {
                    Task {
                        let keys = AuthModel.withdrawReasons.map(\.0).filter { picked.contains($0) }
                        if await auth.withdraw(reasons: keys, detail: detail) { dismiss() }
                    }
                }
                Button("취소", role: .cancel) {}
            }
        }
    }
}
