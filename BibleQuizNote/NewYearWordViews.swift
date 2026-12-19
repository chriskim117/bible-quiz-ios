import SwiftUI
import UIKit

// 2027 신년 말씀 뽑기 화면(2026-12-15) — 명세 ①홈 배너 ③뽑기 화면 ④내 계정 보관함 ⑤구독 회원 아님 안내.
// 응답 해석·모델·카드 그림·저장은 NewYearWord.swift. 소리·진동은 넣지 않는다(앱 정책: 소리는 기본 꺼짐).

/// 이 화면들의 색 — 명세 글자 그대로
enum NewYearWordPalette {
    static let navy = Bq.rgb(0x1F2A44)
    static let night = Bq.rgb(0x141B2E)
    static let ivory = Bq.rgb(0xFBF5E6)
    static let gold = Bq.rgb(0xE9B872)
    static let sub = Bq.rgb(0xD6D2C4)
    static let dim = Bq.rgb(0xC9C4B6)
    static let kakao = Bq.rgb(0xFEE500)
    static let kakaoInk = Bq.rgb(0x191600)
    static let forest = Bq.rgb(0x2C3627)
}

/// 시트·전체 화면을 닫는 움직임 뒤에 다음 창을 연다(겹치면 SwiftUI 가 둘째 창을 버린다 — BqShareHost 와 같은 0.45초)
@MainActor
func newYearWordLater(_ run: @escaping () -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: run)
}

// MARK: - ① 홈 배너

/// 홈 배너 — 말씀 쇼츠 배너 바로 위(HomeSection.newYearWord). 받기 전에는 지난 응답으로 자리만 잡고(누르지 않는다), 없으면 그리지 않는다
struct NewYearWordHomeBanner: View {
    @ObservedObject var model: NewYearWordModel
    let open: (NewYearWordBanner) -> Void
    /// 앱 안 구독을 팔 수 있는가 — 잠긴 배너의 둘째 줄을 고른다(안드로이드 LocalSubscribe.current != null)
    @ObservedObject private var gate = SubscribeAvailability.shared

    var body: some View {
        let banner = NewYearWordBanner.from(model.shown)
        if banner != .hidden {
            Button { open(banner) } label: {
                content(banner)
                    .padding(16)
                    .frame(maxWidth: .infinity, minHeight: 110, alignment: .leading)
                    .background(NewYearWordPalette.navy, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .allowsHitTesting(!model.isPlaceholder)
            .accessibilityHidden(model.isPlaceholder)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label(banner))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("home.newYearWord")
        }
    }

    private func label(_ b: NewYearWordBanner) -> String {
        switch b {
        case .draw: return "\(NewYearWordRules.year) 나의 말씀 뽑기 — 구독 회원. 한 해를 여는 말씀 한 장을 뽑아 보세요"
        case .drawn(let w): return "나의 \(NewYearWordRules.year) 말씀 — \(w.ref). \(w.text). 보기"
        case .locked: return "\(NewYearWordRules.year) 나의 말씀 뽑기 — 구독 회원 전용, \(NewYearWordRules.lockedLine(billing: gate.available)). \(NewYearWordRules.learn)"
        case .hidden: return ""
        }
    }

    @ViewBuilder
    private func content(_ b: NewYearWordBanner) -> some View {
        switch b {
        case .draw:
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("NEW · 구독 회원").font(.system(size: 12, weight: .bold)).foregroundColor(NewYearWordPalette.gold)
                    title
                    Text("한 해를 여는 말씀 한 장을 뽑아 보세요").font(.system(size: 13)).foregroundColor(NewYearWordPalette.sub)
                }
                Spacer(minLength: 0)
                NewYearWordFanThumbs()
            }
        case .drawn(let w):
            HStack(spacing: 12) {
                Image(NewYearWordRules.assetName(background: w.background))
                    .resizable().scaledToFill()
                    .frame(width: 46, height: 82)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("나의 \(NewYearWordRules.year) 말씀 · \(w.ref)")
                        .font(.system(size: 12, weight: .bold)).foregroundColor(NewYearWordPalette.gold).lineLimit(1)
                    Text(w.text)
                        .font(NewYearWordFont.serif(15)).foregroundColor(NewYearWordPalette.ivory)
                        .lineLimit(2).truncationMode(.tail).lineSpacing(3)
                }
                Spacer(minLength: 0)
                Text("보기 ›").font(.system(size: 14, weight: .bold)).foregroundColor(NewYearWordPalette.gold)
            }
        case .locked:
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill").font(.system(size: 11, weight: .bold))
                        Text("구독 회원 전용").font(.system(size: 12, weight: .bold))
                    }
                    .foregroundColor(NewYearWordPalette.gold)
                    title
                    // 앱 안 결제가 꺼졌으면 「구독하면」 대신 이용권 계정 로그인만 말한다(안드로이드 LOCKED_LINE_NO_BILLING)
                    Text(NewYearWordRules.lockedLine(billing: gate.available)).font(.system(size: 13)).foregroundColor(NewYearWordPalette.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                // 안드로이드 — 금색 글자·금색 1 테두리·투명 바탕 알약
                Text(NewYearWordRules.learn)
                    .font(.system(size: 13, weight: .bold)).foregroundColor(NewYearWordPalette.gold)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .overlay(Capsule().stroke(NewYearWordPalette.gold, lineWidth: 1))
            }
        case .hidden:
            EmptyView()
        }
    }

    private var title: some View {
        Text("\(NewYearWordRules.year) 나의 말씀 뽑기")
            .font(NewYearWordFont.serif(20, bold: true)).foregroundColor(NewYearWordPalette.ivory)
            .lineLimit(1).minimumScaleFactor(0.8)
    }
}

/// 상태 A 오른쪽 장식 — 배경 그림 세 장(46×72) sea-sunrise·dawn-meadow·sky-rays 를 −14°·−3°·10°, ±22 로 겹쳐 놓는다(안드로이드 FannedThumbs)
private struct NewYearWordFanThumbs: View {
    private let cards = NewYearWordRules.fanThumbs

    var body: some View {
        ZStack {
            ForEach(cards.indices, id: \.self) { i in
                let c = cards[i]
                Image(NewYearWordRules.assetName(background: c.id))
                    .resizable().scaledToFill()
                    .frame(width: 46, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.white.opacity(0.6), lineWidth: 1))
                    .rotationEffect(.degrees(c.angle))
                    .offset(x: c.dx)
            }
        }
        .frame(width: 96, height: 84)
        .accessibilityHidden(true)
    }
}

// MARK: - ③ 뽑기 화면

/// 뽑기 화면(전체 화면, 배경 #141B2E). 이미 뽑은 사람은 움직임 없이 결과부터
struct NewYearWordDrawScreen: View {
    @ObservedObject var model: NewYearWordModel
    let close: () -> Void
    /// 401 — 로그인 화면으로(부르는 쪽이 이 화면을 닫고 연다)
    let login: () -> Void
    /// 「보관함에 담겼어요 · 보러 가기 ›」 — 내 계정 보관함으로
    let locker: () -> Void

    private enum Phase: Equatable { case ready, shuffling, revealed }

    @State private var phase: Phase = .ready
    @State private var word: NewYearWord?
    @State private var error: String?
    /// 섞기 흔들림(−1…1)
    @State private var shake: CGFloat = 0
    /// 결과 카드 뒤집기(90 → 0)·키우기
    @State private var flip: Double = 0
    @State private var grow: CGFloat = 1
    @State private var actionsShown = false
    @State private var offer = false
    @State private var toast: String?
    @State private var started = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let cardWidth = min(NewYearWordRules.baseWidth, max(160, g.size.width - 48))
            VStack(spacing: 0) {
                topBar
                ScrollView {
                    VStack(spacing: 20) {
                        if phase == .revealed, let w = word {
                            result(w, width: cardWidth)
                        } else if phase == .ready && NewYearWordRules.isOff(model.state) {
                            // 서버가 꺼 두었다(enabled=false) — 뽑기 단추 대신 한 줄(안드로이드 NywPhase.Off)
                            Text(NewYearWordRules.off)
                                .font(.body).foregroundColor(NewYearWordPalette.dim)
                                .multilineTextAlignment(.center)
                                .padding(.top, 48)
                                .accessibilityIdentifier("newYearWord.off")
                        } else {
                            ready
                        }
                    }
                    .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .background(NewYearWordPalette.night.ignoresSafeArea())
        .overlay(alignment: .bottom) { NewYearWordToast(text: $toast) }
        .sheet(isPresented: $offer) {
            NewYearWordOfferSheet(loggedIn: true,
                                  login: { offer = false; newYearWordLater { login() } },
                                  close: { offer = false },
                                  afterSubscribe: {
                                      Task {
                                          await AuthModel.shared.refresh()
                                          await model.load()
                                          if model.banner == .draw { offer = false }
                                      }
                                  })
        }
        .onAppear {
            guard !started else { return }
            started = true
            // 이미 뽑았으면 움직임 없이 결과
            if let w = model.state?.word {
                word = w; phase = .revealed; flip = 0; grow = 1; actionsShown = true
            }
        }
        // 들어올 때 서버에 다시 묻는다(안드로이드 NewYearWordViewModel.load) — 꺼졌으면 「잠시 쉬고 있어요」, 그새 뽑은 것이 있으면 결과.
        // 섞는 중·결과가 나온 뒤에는 늦게 온 읽기로 화면을 되돌리지 않는다
        .task {
            await model.load()
            if phase == .ready, let w = model.state?.word {
                word = w; phase = .revealed; flip = 0; grow = 1; actionsShown = true
            }
        }
    }

    private var topBar: some View {
        ZStack {
            Text(NewYearWordRules.cardBadge).font(.system(size: 17, weight: .bold)).foregroundColor(NewYearWordPalette.ivory)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Button(action: close) {
                    Image(systemName: "chevron.left").font(.system(size: 20, weight: .semibold))
                        .foregroundColor(NewYearWordPalette.ivory)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("뒤로")
                .accessibilityIdentifier("newYearWord.back")
                Spacer()
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 52)
    }

    // 준비 — 제목·부채꼴 카드 7장·「말씀 뽑기」
    private var ready: some View {
        VStack(spacing: 20) {
            Text("한 해를 여는 말씀,\n한 장을 뽑아 보세요")
                .font(NewYearWordFont.serif(24, bold: true)).foregroundColor(NewYearWordPalette.ivory)
                .multilineTextAlignment(.center).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            Text("기도하는 마음으로 버튼을 눌러 주세요").font(.system(size: 14)).foregroundColor(NewYearWordPalette.dim)
            fan
                .padding(.vertical, 8)
            Button(action: start) {
                Text(phase == .shuffling ? "말씀을 섞고 있어요…" : "말씀 뽑기")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(NewYearWordPalette.navy)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(NewYearWordPalette.gold.opacity(phase == .shuffling ? 0.6 : 1),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(phase == .shuffling)
            .accessibilityIdentifier("newYearWord.draw")
            if let e = error {
                Text(e).font(.system(size: 15, weight: .semibold)).foregroundColor(NewYearWordPalette.gold)
                    .accessibilityIdentifier("newYearWord.error")
            }
            Text("100개의 신년 말씀 중 하나가 무작위로 뽑혀요 · 한 해에 한 번")
                .font(.system(size: 12)).foregroundColor(NewYearWordPalette.dim)
                .multilineTextAlignment(.center)
        }
    }

    /// 뒤집힌 카드 7장 — −18°~18° 6° 간격, 회전 기준은 아래쪽. 섞을 때는 좌우로 엇갈려 흔들린다
    private var fan: some View {
        ZStack {
            ForEach(0..<7, id: \.self) { i in
                let angle = -18.0 + 6.0 * Double(i)
                let dir: CGFloat = i.isMultiple(of: 2) ? 1 : -1
                NewYearWordCardBack()
                    .frame(width: 140, height: 240)
                    .rotationEffect(.degrees(angle + Double(shake * dir) * 8), anchor: .bottom)
                    .offset(x: shake * dir * CGFloat(28 + i * 4))
            }
        }
        .frame(height: 290)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func result(_ w: NewYearWord, width: CGFloat) -> some View {
        VStack(spacing: 20) {
            NewYearWordCard(word: w, width: width)
                .scaleEffect(grow)
                .rotation3DEffect(.degrees(flip), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
            if actionsShown {
                VStack(spacing: 14) {
                    NewYearWordActionRow(word: w, saveBackground: NewYearWordPalette.ivory, saveInk: NewYearWordPalette.navy,
                                         height: 52, notify: { toast = $0 })
                    Button(action: locker) {
                        Text("보관함에 담겼어요 · 보러 가기 ›")
                            .font(.system(size: 15, weight: .semibold)).foregroundColor(NewYearWordPalette.gold)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("newYearWord.locker")
                }
                .transition(.opacity)
            }
        }
    }

    /// 「말씀 뽑기」 — 섞기(약 1.6초)와 POST 를 함께, 둘 다 끝나면 뒤집는다
    private func start() {
        guard phase == .ready else { return }
        error = nil
        phase = .shuffling
        Task { @MainActor in
            async let outcome = model.draw()
            await shuffle()
            let o = await outcome
            switch o {
            case .word(let w, _):
                await reveal(w)
            case .login:
                phase = .ready
                close()
                login()
            case .subscribe:
                phase = .ready
                offer = true
            case .failed:
                phase = .ready
                error = NewYearWordRules.drawFailed
            }
        }
    }

    /// 두 번 흔들기 — 0.32초 × 5 = 1.6초. 움직임 줄이기를 켠 사람은 흔들지 않고 잠깐 기다린다
    private func shuffle() async {
        if reduceMotion {
            try? await Task.sleep(nanoseconds: 600_000_000)
            return
        }
        for v: CGFloat in [1, -1, 1, -1, 0] {
            withAnimation(.easeInOut(duration: 0.32)) { shake = v }
            try? await Task.sleep(nanoseconds: 320_000_000)
        }
    }

    /// 카드가 Y축으로 뒤집히며(0.75초, 살짝 커지며) 나온다 → 0.6초 뒤 단추가 서서히
    private func reveal(_ w: NewYearWord) async {
        shake = 0
        word = w
        if reduceMotion {
            flip = 0; grow = 1
            withAnimation(.easeInOut(duration: 0.3)) { phase = .revealed }
        } else {
            flip = 90; grow = 0.55
            phase = .revealed
            // 처음 값(옆으로 선 카드)이 한 번 그려진 뒤에 움직인다
            try? await Task.sleep(nanoseconds: 30_000_000)
            withAnimation(.easeOut(duration: 0.75)) { flip = 0; grow = 1 }
        }
        try? await Task.sleep(nanoseconds: 600_000_000)
        withAnimation(.easeIn(duration: 0.4)) { actionsShown = true }
    }
}

/// 뒤집힌 카드 한 장 — 남색 바탕·금색 테두리
private struct NewYearWordCardBack: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(NewYearWordPalette.navy)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(NewYearWordPalette.gold, lineWidth: 2))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(NewYearWordPalette.gold.opacity(0.35), lineWidth: 1).padding(8))
            .overlay(Text("✦").font(.system(size: 26)).foregroundColor(NewYearWordPalette.gold))
            .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
    }
}

// MARK: - 저장·공유 단추

/// 공유 창에 넘길 것
struct NewYearWordShareItem: Identifiable {
    let id = UUID()
    let items: [Any]
}

/// 「이미지 저장」·「카카오톡 공유」 두 단추 — 뽑기 결과와 보관함이 같이 쓴다.
/// 카카오톡 공유는 기기 공유 창(카카오톡을 고를 수 있다)으로 카드 이미지와 글을 보낸다 — 카카오 SDK 의 피드 공유는
/// 서버에 올린 그림 주소만 받으므로 기기에서 그린 카드는 공유 창으로 간다(명세 「iOS 는 시스템 공유 창」)
struct NewYearWordActionRow: View {
    let word: NewYearWord
    let saveBackground: Color
    let saveInk: Color
    let height: CGFloat
    let notify: (String) -> Void
    @State private var busy = false
    @State private var share: NewYearWordShareItem?

    var body: some View {
        HStack(spacing: 10) {
            Button(action: save) {
                Label(NewYearWordRules.saveLabel, systemImage: "square.and.arrow.down")
                    .font(.system(size: 15, weight: .bold)).foregroundColor(saveInk)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: height)
                    .background(saveBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(busy)
            .accessibilityIdentifier("newYearWord.save")
            Button(action: shareKakao) {
                Label(NewYearWordRules.shareLabel, systemImage: "message.fill")
                    .font(.system(size: 15, weight: .bold)).foregroundColor(NewYearWordPalette.kakaoInk)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: height)
                    .background(NewYearWordPalette.kakao, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(busy)
            .accessibilityIdentifier("newYearWord.share")
        }
        .sheet(item: $share) { s in GroupShareSheet(items: s.items) }
    }

    private func save() {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            guard let image = NewYearWordImage.render(word) else { notify(NewYearWordRules.saveFailed); return }
            let r = await NewYearWordImage.save(image)
            notify(NewYearWordImage.message(r))
        }
    }

    private func shareKakao() {
        guard !busy else { return }
        guard let image = NewYearWordImage.render(word) else { notify(NewYearWordRules.saveFailed); return }
        share = NewYearWordShareItem(items: [image, NewYearWordRules.shareText(ref: word.ref)])
    }
}

/// 잠깐 떴다 사라지는 한 줄 알림
struct NewYearWordToast: View {
    @Binding var text: String?

    var body: some View {
        // 비어 있어도 남는 칸(ZStack)에 붙여야 사라지는 움직임·시간 재기가 돈다(Group 은 안의 칸마다 붙는다)
        ZStack {
            if let t = text {
                Text(t)
                    .font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(Color.black.opacity(0.78), in: Capsule())
                    .padding(.horizontal, 24).padding(.bottom, 28)
                    .transition(.opacity)
                    .onAppear { UIAccessibility.post(notification: .announcement, argument: t) }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: text)
        .task(id: text) {
            guard text != nil else { return }
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            guard !Task.isCancelled else { return }
            text = nil
        }
    }
}

// MARK: - ④ 내 계정 › 보관함

/// 보관함 묶음 — 접기 줄 「2027 나의 말씀」 + 오른쪽 작은 장절. 말씀이 없으면 묶음 자체를 그리지 않는다(뽑기는 홈 배너에서만)
struct NewYearWordLockerSection: View {
    @ObservedObject var model: NewYearWordModel
    @State private var open = false
    @State private var big = false
    @State private var toast: String?

    var body: some View {
        if let w = model.lockerWord {
            Section("보관함") {
                DisclosureGroup(isExpanded: $open) {
                    content(w)
                } label: {
                    HStack(spacing: 8) {
                        Text(NewYearWordRules.cardBadge).font(.body.weight(.semibold)).foregroundStyle(Bq.accent)
                        Spacer(minLength: 4)
                        Text(w.ref).font(.footnote).foregroundStyle(Bq.muted).lineLimit(1)
                    }
                    // 「보러 가기」로 왔으면 펼쳐 둔다 — 늘 보이는 접기 줄에 붙인다(Section 수식어는 줄마다 붙는다)
                    .onAppear {
                        if model.openLockerOnce { open = true; model.openLockerOnce = false }
                    }
                    .onChange(of: model.openLockerOnce) { v in
                        if v { open = true; model.openLockerOnce = false }
                    }
                }
                .accessibilityIdentifier("account.newYearWord")
            }
        }
    }

    @ViewBuilder
    private func content(_ w: NewYearWord) -> some View {
        VStack(spacing: 12) {
            if let d = NewYearWordRules.drawnLabel(w.drawnAt) {
                Text(d).font(.footnote).foregroundStyle(Bq.muted).frame(maxWidth: .infinity)
            }
            // 폭 294 — 좁은 화면에서는 줄인다(9:16 유지)
            Color.clear
                .aspectRatio(NewYearWordRules.baseWidth / NewYearWordRules.baseHeight, contentMode: .fit)
                .frame(maxWidth: 294)
                .overlay(GeometryReader { g in NewYearWordCard(word: w, width: g.size.width) })
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { big = true }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(NewYearWordRules.cardBadge) 카드 — \(w.ref). \(w.text)")
                .accessibilityHint("크게 보기")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { big = true }
                .accessibilityIdentifier("account.newYearWord.card")
            Text("카드를 누르면 크게 볼 수 있어요").font(.footnote).foregroundStyle(Bq.muted)
            NewYearWordActionRow(word: w, saveBackground: NewYearWordPalette.forest, saveInk: .white, height: 50,
                                 notify: { toast = $0 })
            if let t = toast {
                // 목록 안에서는 떠 있는 알림 대신 단추 아래 한 줄(CertView 와 같은 방식)
                Text(t).font(.callout).foregroundStyle(Bq.accentStrong).frame(maxWidth: .infinity)
                    .task(id: t) {
                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                        if toast == t { toast = nil }
                    }
            }
        }
        .padding(.vertical, 8)
        // 크게 보기 — 카드가 있는 펼친 줄 하나에만 붙인다
        .fullScreenCover(isPresented: $big) {
            NewYearWordBigView(word: w) { big = false }
        }
    }
}

/// 크게 보기(전체 화면) — 누르거나 닫기로 닫는다
struct NewYearWordBigView: View {
    let word: NewYearWord
    let close: () -> Void

    var body: some View {
        GeometryReader { g in
            let w = min(g.size.width - 32, (g.size.height - 80) * NewYearWordRules.baseWidth / NewYearWordRules.baseHeight)
            ZStack {
                Color.black.ignoresSafeArea()
                NewYearWordCard(word: word, width: max(120, w))
                    .onTapGesture(perform: close)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 18, weight: .bold)).foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.18), in: Circle())
            }
            .padding(12)
            .accessibilityLabel("닫기")
            .accessibilityIdentifier("newYearWord.big.close")
        }
    }
}

// MARK: - ⑤ 구독 회원 아님 안내

/// 아래에서 올라오는 안내 — 구독은 앱에 이미 있는 「구독하기」(SubscribeCta → 내 이용권 StoreKit 화면)와 같은 길·같은 정책.
/// 앱 안 구독이 꺼졌으면(SubscribeCta 가 그려지지 않는다) 「내 이용권」과 같은 안내 문장만 둔다. 손님은 로그인으로 보낸다
struct NewYearWordOfferSheet: View {
    let loggedIn: Bool
    let login: () -> Void
    let close: () -> Void
    /// 구독 화면을 닫은 뒤 — 부른 쪽이 구독 상태를 다시 읽는다
    let afterSubscribe: () -> Void
    @ObservedObject private var gate = SubscribeAvailability.shared

    private let points = ["무작위로 뽑는 한 해의 말씀 카드", "휴대폰에 이미지로 저장", "카카오톡으로 친구에게 공유"]

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                ZStack {
                    thumb("blossom-sky", angle: -8, x: -30)
                    thumb("sky-rays", angle: 8, x: 30)
                }
                .frame(height: 150)
                .padding(.top, 12)
                .accessibilityHidden(true)
                Text("구독 회원 전용 선물이에요")
                    .font(NewYearWordFont.serif(22, bold: true)).foregroundStyle(Bq.title)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("신년 말씀 100개 중 한 장을 뽑아\n보관함에 간직하고 친구에게 보낼 수 있어요.")
                    .font(.body).foregroundStyle(Bq.body).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(points, id: \.self) { p in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Bq.accent).accessibilityHidden(true)
                            Text(p).font(.body).foregroundStyle(Bq.body)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Bq.softPanel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                if loggedIn {
                    SubscribeCta(from: "new_year_word", label: "구독하고 말씀 뽑기", strong: true, wide: true, onClose: afterSubscribe)
                    if !gate.available {
                        Text(StoreCopy.noSale).font(.footnote).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
                    }
                } else {
                    Button(NewYearWordRules.sheetLogin, action: login)
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("newYearWord.offer.login")
                }
                Button("다음에 할게요", action: close)
                    .font(.body).foregroundStyle(Bq.muted)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("newYearWord.offer.later")
            }
            .padding(.horizontal, 24).padding(.bottom, 24)
        }
        .background(Bq.page.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task { await gate.refresh() }
    }

    private func thumb(_ id: String, angle: Double, x: CGFloat) -> some View {
        Image(NewYearWordRules.assetName(background: id))
            .resizable().scaledToFill()
            .frame(width: 78, height: 139)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
            .rotationEffect(.degrees(angle))
            .offset(x: x)
    }
}
