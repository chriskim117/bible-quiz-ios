import SafariServices
import SwiftUI

struct SettingsView: View {
    @AppStorage("textScale") private var textScaleRaw = TextScale.normal.rawValue
    @State private var web: WebPage?

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
        return "\(v) (\(b))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section("읽기") {
                    Picker("글자 크기", selection: $textScaleRaw) {
                        ForEach(TextScale.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    Text("태초에 하나님이 천지를 창조하시니라")
                        .font(.system(size: (TextScale(rawValue: textScaleRaw) ?? .normal).bodySize))
                        .foregroundStyle(Bq.body)
                        .accessibilityLabel("글자 크기 미리보기")
                }

                Section("계정") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("손님으로 이용 중").foregroundStyle(Bq.body)
                        Text("기록은 이 기기에 묶여 있어요. 로그인은 다음 판에서 열려요.")
                            .font(.footnote).foregroundStyle(Bq.muted)
                    }
                }

                // 앱 호스트(play)의 문서만 연다 — 본 사이트는 판매 화면이 있어 앱에서 이어 주지 않는다(안드로이드와 같은 경계).
                Section("안내") {
                    link("앱 사용 정보", "/help")
                    link("이용약관", "/terms")
                    link("개인정보처리방침", "/privacy")
                    link("오픈소스 라이선스", "/licenses")
                }

                Section("저작권") {
                    Text(Copyright.notice).font(.footnote).foregroundStyle(Bq.muted)
                    Text("제목 글꼴: 고운돋움(SIL Open Font License 1.1)").font(.footnote).foregroundStyle(Bq.muted)
                }

                Section {
                    LabeledContent("버전", value: version)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Bq.page.ignoresSafeArea())
            .navigationTitle("설정")
            .sheet(item: $web) { SafariView(url: $0.url).ignoresSafeArea() }
        }
    }

    private func link(_ title: String, _ path: String) -> some View {
        Button {
            web = WebPage(url: URL(string: ApiClient.shared.origin.absoluteString + path)!)
        } label: {
            HStack {
                Text(title).foregroundStyle(Bq.body)
                Spacer()
                Image(systemName: "arrow.up.right.square").foregroundStyle(Bq.muted)
            }
        }
    }
}

struct WebPage: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
