import SwiftUI

// 말씀 순환 화면 부품 — 「내 말로 한 줄」 입력칸과 구절 카드(아래 시트 하나).
// 구절 카드는 성경 절 메뉴·정원 구절·쇼츠 「…」·퀴즈 결과 「이 구절 더 보기」가 모두 연다. 새 화면·새 탭이 아니라 시트 하나다.

// MARK: - 내 말로 한 줄

@MainActor
final class LineModel: ObservableObject {
    let verseId: Int
    @Published var text = ""
    @Published var share = false
    @Published var busy = false
    @Published var outcome: JournalLine.Outcome?

    init(verseId: Int) { self.verseId = verseId }

    var canSave: Bool { !busy && !JournalLine.normalize(text).isEmpty }

    func save() async {
        guard canSave else { return }
        busy = true
        let wantShare = share && AppSwitches.shared.isOn("groupPosts")
        let r = await GardenNet.post(JournalLine.path, JournalLine.body(verseId: verseId, text: text, share: wantShare))
        var o = r.map { JournalLine.parse(status: $0.status, data: $0.data) } ?? .failed(JournalLine.failedText)
        // 닉네임을 아직 안 정해 나눔만 막혔다 — 확정 창 → 정하면 같은 글을 나눔에만 다시 보낸다(묵상 기록은 이미 남았다)
        if case .saved(let id, let ref, .failed(let code, _)?) = o, code == NicknamePromptCopy.requiredCode,
           await NicknamePromptModel.shared.ask(.required) {
            let content = JournalLine.normalize(text)
            let n = await NicknameGate.send({ (r: GardenRaw?) in NicknameGate.isRequired(r) }) {
                await GardenNet.post("/api/notes", ["verseId": self.verseId, "content": content])
            }
            if let n, n.ok, let s = n.decode(NoteSaved.self), let nid = s.id, !nid.isEmpty {
                o = .saved(entryId: id, reference: ref, share: .shared(id: nid, hidden: s.hidden == true))
            } else {
                o = .saved(entryId: id, reference: ref, share: .failed(code: n?.error?.code ?? "", error: n?.error?.error ?? "나눔에 올리지 못했어요."))
            }
        }
        busy = false
        outcome = o
        if case .saved = o { text = "" }
    }
}

/// 해설 끝·구절 카드의 입력칸 하나 — 내 묵상 기록에 남기고(나만 봄), 원하면 나눔에도. 손님은 안내 한 줄, journal 스위치가 꺼지면 숨김.
struct LineComposerView: View {
    @StateObject private var model: LineModel
    @ObservedObject private var flags = FeatureFlags.shared
    @ObservedObject private var auth = AuthModel.shared

    init(verseId: Int) { _model = StateObject(wrappedValue: LineModel(verseId: verseId)) }

    var body: some View {
        if model.outcome == .disabled {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(width: 0, height: 0).task { await flags.refresh() }
                if flags.isOn("journal") { content }
            }
        }
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LoopCopy.lineTitle).font(.body.weight(.bold)).foregroundStyle(Bq.title).accessibilityAddTraits(.isHeader)
            if (auth.loaded && auth.user == nil) || model.outcome == .guest {
                Text(LoopCopy.lineGuest).font(.callout).foregroundStyle(Bq.muted).accessibilityIdentifier("line.guest")
            } else {
                TextField(LoopCopy.linePlaceholder, text: Binding(get: { model.text }, set: { model.text = String($0.prefix(LoopCopy.lineMax)) }), axis: .vertical)
                    .lineLimit(2...5)
                    .disabled(model.busy)
                    .padding(12)
                    .background(Bq.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Bq.line, lineWidth: 1))
                    .accessibilityIdentifier("line.input")
                // 나눔 올리기는 구독 회원 기능 — 무료 회원에게 켤 수 있는 스위치를 보이면 저장 뒤에야 막힌다(2026-12-06 검수)
                if JournalLine.canShare(plan: auth.user?.plan) {
                    Toggle(LoopCopy.lineShare, isOn: $model.share).font(.callout).tint(Bq.accent).disabled(model.busy)
                        .bqSwitchHidden("groupPosts")
                }
                HStack {
                    Text("\(model.text.count)/\(LoopCopy.lineMax)").font(.footnote).foregroundStyle(Bq.muted)
                    Spacer()
                    Button(model.busy ? "남기는 중…" : LoopCopy.lineSave) { Task { await model.save() } }
                        .buttonStyle(PrimaryButtonStyle()).frame(width: 112)
                        .disabled(!model.canSave)
                        .accessibilityIdentifier("line.save")
                }
                if let o = model.outcome {
                    let msg = JournalLine.message(o)
                    if !msg.isEmpty {
                        Text(msg).font(.callout).foregroundColor(isError(o) ? GardenStyle.warn : Bq.accentStrong)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func isError(_ o: JournalLine.Outcome) -> Bool {
        if case .failed = o { return true }
        return false
    }
}

// MARK: - 구절 카드

/// 구절 카드를 여는 값 — 본문을 아는 자리(성경·정원·쇼츠·결과)가 넘긴다. 정원 단계를 모르면 카드가 정원 요약에서 찾는다
struct VerseCardTarget: Identifiable, Equatable {
    let verseId: Int
    let reference: String
    let text: String
    var stage: Int? = nil
    var nextReviewAt: String? = nil
    /// 열자마자 펼칠 줄(결과 「다음 한 걸음」)
    var expand: VerseCardAction? = nil
    var id: String { "\(verseId)-\(expand?.rawValue ?? "")" }
}

@MainActor
final class VerseCardModel: ObservableObject {
    @Published var stage: Int?
    @Published var nextReviewAt: String?
    @Published var gardenKnown = false

    func load(_ t: VerseCardTarget) async {
        if let s = t.stage { stage = s; nextReviewAt = t.nextReviewAt; gardenKnown = true; return }
        guard case .ok(_, let d) = await ApiClient.shared.get("/api/garden/summary"), let sum = ApiClient.decode(GardenSummary.self, d) else { return }
        if let p = sum.planted.first(where: { $0.verseId == t.verseId }) { stage = p.stage; nextReviewAt = p.nextReviewAt }
        gardenKnown = true
    }

    static func status(stage: Int?, nextReviewAt: String?, now: Double = Date().timeIntervalSince1970 * 1000) -> String {
        guard let stage else { return "아직 정원에 심지 않은 구절이에요. 맞히면 심겨요." }
        if stage >= Garden.maxStage { return "\(Garden.stageIcons[Garden.maxStage]) 열매까지 자랐어요" }
        let icon = Garden.stageIcons[min(max(stage, 0), Garden.maxStage)]
        guard let at = nextReviewAt else { return "\(icon) \(Garden.label(stage))" }
        return Garden.isDue(at, now: now) ? "\(icon) \(Garden.label(stage)) · 💧 물 줄 때" : "\(icon) \(Garden.label(stage)) · \(GardenDate.kst(at)) 물주기"
    }
}

/// 구절 카드 몸통 — 본문·듣기·정원 상태 + 다섯 줄(외우기·해설·내 말로 한 줄·이 구절 나눔·건네기).
/// 외우기만 밖으로 나가고(퀴즈), 나머지는 카드 안에서 펼친다. [extra] 가 있으면 정원 상태 줄 대신 그것(정원의 물주기 단추).
struct VerseCardBody<Extra: View>: View {
    let target: VerseCardTarget
    let memorize: (Int) -> Void
    @ViewBuilder var extra: () -> Extra
    @StateObject private var model = VerseCardModel()
    @ObservedObject private var flags = FeatureFlags.shared
    @ObservedObject private var switches = AppSwitches.shared
    @State private var open: VerseCardAction?

    init(target: VerseCardTarget, memorize: @escaping (Int) -> Void, @ViewBuilder extra: @escaping () -> Extra) {
        self.target = target
        self.memorize = memorize
        self.extra = extra
        _open = State(initialValue: target.expand)
    }

    private var actions: [VerseCardAction] {
        VerseCardAction.allCases.filter { ($0 != .line || flags.isOn("journal")) && ($0 != .give || switches.isOn("cardShare")) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 영상 쇼츠에서 연 카드는 본문이 없다(12-14) — 빈 줄을 두지 않는다
            if !target.text.isEmpty {
                Text(target.text).font(Bq.display(18, relativeTo: .body)).foregroundStyle(Bq.body).lineSpacing(6).textSelection(.enabled)
            }
            ListenButton(verseId: target.verseId, title: target.reference).bqSwitchHidden("narration")
            if Extra.self == EmptyView.self {
                if model.gardenKnown {
                    Text(VerseCardModel.status(stage: model.stage, nextReviewAt: model.nextReviewAt)).font(.callout).foregroundStyle(Bq.muted)
                        .accessibilityIdentifier("versecard.garden")
                }
            } else {
                extra()
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(actions) { a in
                    row(a)
                    if open == a && a != .memorize { section(a) }
                }
            }
        }
        .task { await model.load(target); await flags.refresh() }
    }

    private func row(_ a: VerseCardAction) -> some View {
        Button {
            if a == .memorize { memorize(target.verseId) } else { withAnimation { open = open == a ? nil : a } }
        } label: {
            HStack(spacing: 10) {
                Text(a.icon)
                Text(a.label).font(.body.weight(.semibold)).foregroundStyle(Bq.title)
                Spacer()
                if a == .memorize {
                    // 밖으로 나가는 줄 — 끝 표지는 GO 알약(12-15 시안 6번)
                    Text(a.go).font(.callout).foregroundStyle(Bq.accentStrong)
                    GoPill()
                } else {
                    Text(a.go + (open == a ? " ▲" : " ▼")).font(.callout).foregroundStyle(Bq.accentStrong)
                }
            }
            .padding(.horizontal, 14).frame(minHeight: 48)
            .background(open == a ? Bq.softPanel : Bq.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Bq.line, lineWidth: 1))
        }
        .buttonStyle(GoRowButtonStyle())
        .accessibilityIdentifier("versecard.\(a.rawValue)")
    }

    @ViewBuilder private func section(_ a: VerseCardAction) -> some View {
        switch a {
        case .commentary: DeeperCardView(verseId: target.verseId, showLine: false)
        case .line: LineComposerView(verseId: target.verseId)
        case .notes: VerseNotesCardView(verseId: target.verseId, autoload: true).bqSwitchNote("groupPosts")
        case .give:
            // 안드로이드 LoopUi.kt GiveSection — 구절 카드 공유(/v/ 짧은 주소 + 내 초대 코드) 다음에 말씀 선물
            VStack(alignment: .leading, spacing: 8) {
                BqShareButton(request: .verseCard(verseId: target.verseId, reference: target.reference,
                                                  origin: ApiClient.shared.origin.absoluteString, userCode: AuthModel.shared.user?.userCode)) {
                    Text("↗ 카드로 건네기").frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("versecard.give.card")
                VerseGiftCardView(verseId: target.verseId, open: true)
            }
        case .memorize: EmptyView()
        }
    }
}

extension VerseCardBody where Extra == EmptyView {
    init(target: VerseCardTarget, memorize: @escaping (Int) -> Void) {
        self.init(target: target, memorize: memorize) { EmptyView() }
    }
}

/// 구절 카드 시트 — 제목(참조)·닫기 + 몸통. 외우기는 시트를 닫은 뒤 [memorize] 를 부른다(시트가 내려간 뒤에 다음 화면을 띄운다)
struct VerseCardSheet: View {
    let target: VerseCardTarget
    let memorize: (Int) -> Void
    let close: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VerseCardBody(target: target) { v in
                        close()
                        VerseCardSheet.afterDismiss { memorize(v) }
                    }
                    CopyrightFooter()
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Bq.page.ignoresSafeArea())
            .navigationTitle(Self.title(target.reference))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기", action: close) } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    /// 시트 제목 — 안드로이드 VerseCardSheet 머리 「📖 {참조}」와 같다
    static func title(_ reference: String) -> String { "📖 " + reference }

    /// 시트가 내려가는 동안 다른 화면을 띄우면 SwiftUI 가 무시한다 — 내려간 뒤에 부른다
    static func afterDismiss(_ run: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: run)
    }
}

/// 「이 구절 더 보기」 — 결과 「다음 한 걸음」 아래 가운데 밑줄 글자 링크(안드로이드 NextStepBlock 의 BqTextLink(strong) — 「📖」 없이)
struct VerseCardMoreButton: View {
    static let title = LoopCopy.verseCardMore
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(Self.title).font(.body.weight(.semibold)).underline().foregroundStyle(Bq.accentStrong).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("versecard.more")
    }
}
