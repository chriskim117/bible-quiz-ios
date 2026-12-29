import SwiftUI
import UIKit

/// 말씀 쇼츠 — 전체 화면 전용(안드로이드 1.1.23 Shorts.kt). 배경 그림이 화면 끝까지, 위에 겹침막, 흰 글자.
/// 본문은 맨 위 줄 바로 아래부터 · 한 화면 자동 글자 크기 · 스크롤 없음. 오른쪽 세로 단추 줄(좋아요·나눔·해설·듣기·공유).
/// 맨 위 줄: ✕ · 오늘의 말씀 진행 막대 · 출처 표지. 두 번 두드리면 좋아요(취소는 오른쪽 하트로만).
/// 대비 높이기·투명도 줄이기면 그림 없이 단색+짙은 글자. 소리는 누를 때만, 넘기면 멈춘다.
/// 닫기: ✕ · 왼쪽 끝에서 오른쪽으로 밀기 · VoiceOver 두 손가락 문지르기 — 모두 들어오기 전 화면으로.
struct ShortsView: View {
    let close: () -> Void
    let openLogin: () -> Void

    @StateObject private var model: ShortsModel
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var pageIndex = 0
    @State private var sheet: ShortsSheetTarget?
    @State private var openedSheet: ShortsSheetTarget?
    @State private var quiz: QuizLaunch?
    @State private var coach = false
    /// 해설 쇼츠(카드의 「🎬 해설 보기」) — 전체 화면
    @State private var commentary: CommentaryShortsLaunch?
    /// 영상 쇼츠(계약 SHORTS-VIDEO-20261213 §3) — 목록이 1편 이상일 때만 맨 위 가운데 「말씀 | 영상」
    @StateObject private var videos: ShortsVideoModel
    @State private var mode: ShortsMode
    /// 「영상」 피드를 열 때의 첫 편 — 마지막으로 본 편, 또는 「▶ 영상 해설」을 누른 절의 편
    @State private var videoStart = 0
    /// 영상 피드에서 한 번이라도 자리를 잡았다 — 그 뒤로는 공유받은 편이 아니라 보던 편에서 다시 연다
    @State private var videoMoved = false

    init(start: Int?, video: String? = nil, close: @escaping () -> Void, openLogin: @escaping () -> Void) {
        self.close = close
        self.openLogin = openLogin
        // 12-14 사용자 결정: 쇼츠는 「영상」으로 연다 — 특정 구절로 들어오면(성경 탭 「쇼츠로 보기」 등) 「말씀」. 영상 공유 링크(video)는 「영상」
        _mode = State(initialValue: start == nil || video != nil ? .video : .word)
        _model = StateObject(wrappedValue: ShortsModel(start: start, loggedIn: {
            AuthModel.shared.loaded ? AuthModel.shared.user != nil : nil
        }))
        _videos = StateObject(wrappedValue: ShortsVideoModel(loggedIn: {
            AuthModel.shared.loaded ? AuthModel.shared.user != nil : nil
        }, sharedVideo: video))
    }

    private var showVideo: Bool { mode == .video && videos.available }

    /// 「로그인하기」 — 쇼츠를 닫고 /login?next=/shorts?start=절 로(안드로이드 Shorts.kt PageNotes). 로그인을 마치면 LoginNext 가 그 절 쇼츠를 다시 연다
    private func openLoginReturning(_ verseId: Int) {
        close()
        PushRouter.shared.open(url: ShortsCopy.loginPath(verseId))
    }

    private var useBackground: Bool {
        ShortsLook.useBackground(highContrast: contrast == .increased, reduceTransparency: reduceTransparency, hasImages: ShortsBackgrounds.available)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Bq.page.ignoresSafeArea()
            if showVideo {
                ShortsVideoFeedView(videos: videos, items: videos.items, words: model, mode: $mode, start: videoMoved ? videoStart : (videos.sharedIndex ?? videoStart),
                                    close: close, openLogin: openLogin, openLoginReturning: openLoginReturning(_:), onIndex: { videoStart = $0; videoMoved = true },
                                    openSheet: presentSheet(_:), covered: sheet != nil || quiz != nil, openQuiz: openQuiz(_:))
            } else {
                content
                    .fullScreenCover(item: $commentary) { launch in
                        // 「해설 전문 보기」 — 안드로이드처럼 해설 화면을 닫고 이 쇼츠의 「말씀 더 깊이」 시트(덮개가 내려간 뒤에)
                        CommentaryShortsView(launch: launch, close: { commentary = nil }, openFull: { v in
                            VerseCardSheet.afterDismiss { presentSheet(ShortsSheetTarget(kind: .deeper, verseId: v)) }
                        })
                    }
                // 구절이 없는 화면(불러오는 중·오류)에도 닫는 길은 같은 자리에 — 영상이 있으면 전환도 함께
                if model.items.isEmpty {
                    if videos.available {
                        ShortsHeader(onBg: false, mode: $mode, close: close)
                    } else {
                        ShortsCloseButton(onBg: false, action: close).padding(8)
                    }
                }
            }
            if coach {
                ShortsCoachMarkView(animate: !reduceMotion) { withAnimation { coach = false } }
                    .transition(.opacity)
            }
        }
        .task { await model.open() }
        .task { await videos.open() }
        .onChange(of: mode) { m in
            guard m == .video else { return }
            // 말씀 듣기는 멈추고, 말씀 쪽에서 바꾼 좋아요가 영상 쪽 기록을 이기게
            model.stopAudio()
            videos.forget(known: Set(model.items.map(\.verseId)))
        }
        .task { if !AuthModel.shared.loaded { await AuthModel.shared.refresh(shared: true) } }
        .onAppear { if !coach { coach = ShortsCoachMark.takeTurn(introSeen: Onboarding.shared.introSeen) } }
        .onDisappear { model.stopAudio() }
        .sheet(item: $sheet, onDismiss: {
            // 나눔을 남기거나 지웠을 수 있다 — 그 절의 나눔 수를 다시 읽는다(계약 §4)
            if let s = openedSheet, s.kind == .notes {
                Task { await model.refreshNoteCount(s.verseId) }
                Task { await videos.refreshNoteCount(s.verseId) }
            }
            openedSheet = nil
        }) { target in
            let item = model.items.first { $0.verseId == target.verseId }
            // 영상 피드에서 연 시트 — 말씀 피드에 없는 절이면 영상의 구절 위치를 쓴다(본문은 비운다)
            let ref = item?.ref ?? videos.items.first { $0.verseId == target.verseId }?.ref ?? ""
            ShortsSheetView(target: target, ref: ref, text: item?.text ?? "", memorize: { v in
                sheet = nil
                VerseCardSheet.afterDismiss { openQuiz(v) }
            }) { sheet = nil }
        }
        .fullScreenCover(item: $quiz) { launch in
            NavigationStack {
                QuizView(entry: launch.entry, embedded: true)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { quiz = nil } } }
            }
        }
        .accessibilityAction(.escape) { close() }
    }

    @ViewBuilder private var content: some View {
        if model.off {
            ShortsMessage(title: ShortsCopy.offTitle, text: ShortsCopy.offBody) {
                Button("다시 보기") { Task { await model.retry() } }.buttonStyle(SecondaryButtonStyle())
            }
        } else if !model.loaded, let e = model.error {
            ShortsMessage(title: "말씀을 불러오지 못했어요", text: e) {
                Button("다시 시도") { Task { await model.retry() } }.buttonStyle(PrimaryButtonStyle())
            }
        } else if !model.loaded {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.items.isEmpty {
            ShortsMessage(title: ShortsCopy.end, text: ShortsCopy.empty) {
                Button(ShortsCopy.close, action: close).buttonStyle(SecondaryButtonStyle())
            }
        } else {
            pager
        }
    }

    private var pager: some View {
        let bg = useBackground
        let switcher = videos.available
        let onItem: Bool = { if case .item = model.pages.kind(pageIndex) { return true }; return false }()
        return GeometryReader { outer in
            // 전환 줄이 있으면 본문을 그만큼 내린다(✕·진행 막대·전환이 겹치지 않게)
            let insets = outer.safeAreaInsets
            let shifted = EdgeInsets(top: insets.top + (switcher ? Self.switchShift : 0), leading: insets.leading,
                                     bottom: insets.bottom, trailing: insets.trailing)
            ZStack(alignment: .top) {
                ShortsPager(count: model.pageCount, index: $pageIndex, animate: !reduceMotion, onEdgeBack: close,
                            next: { step(+1) }, previous: { step(-1) }) { i in
                    page(i, bg: bg, insets: shifted)
                }
                .ignoresSafeArea()
                VStack(spacing: 0) {
                    // 전환 줄이 있으면 출처 표지는 그 줄 오른쪽(안드로이드 Shorts.kt TopBar videoToggle — ✕ · 전환 · 표지), 진행 막대는 그 아래
                    if switcher { ShortsHeader(onBg: bg && onItem, mode: $mode, close: close, badge: sourceBadge) }
                    ShortsTopBar(model: model, page: pageIndex, onBg: bg, close: close, showClose: !switcher)
                }
            }
        }
        // 다시 받은 목록(다시 시도·bad_cursor)은 새 넘김으로 — 첫 절이 바뀌면 처음 자리부터
        .id(model.items.first?.verseId)
        .onChange(of: model.items.first?.verseId) { _ in pageIndex = model.pages.pageOf(item: model.page) }
        .onChange(of: pageIndex) { i in Task { await model.onPageIndex(i) } }
    }

    /// 지금 쪽의 출처 표지(오늘의 말씀·절기 말씀…) — 구절 쪽이 아니면 없음
    private var sourceBadge: String? {
        guard case .item(let k) = model.pages.kind(pageIndex), model.items.indices.contains(k) else { return nil }
        return ShortsCopy.sourceLabel(model.items[k].source)
    }

    /// 전환 줄(ShortsHeader)이 있을 때 본문을 내리는 높이 — 진행 막대 줄이 ✕ 없이 그 아래로 내려간 만큼
    static let switchShift: CGFloat = 36

    /// 말씀 카드 「▶ 영상 해설」 — 「영상」 피드로 바꾸고 그 영상부터
    private func openVideo(_ verseId: Int) {
        guard let k = videos.index(of: verseId) else { return }
        model.stopAudio()
        videoStart = k
        mode = .video
    }

    private func step(_ d: Int) {
        let target = min(max(pageIndex + d, 0), max(model.pageCount - 1, 0))
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) { pageIndex = target }
    }

    @ViewBuilder private func page(_ i: Int, bg: Bool, insets: EdgeInsets) -> some View {
        switch model.pages.kind(i) {
        case .item(let k):
            if model.items.indices.contains(k) {
                ShortsPageView(item: model.items[k], current: k == model.page && pageIndex == i, model: model,
                               background: bg ? ShortsBackgrounds.name(forVerse: model.items[k].verseId) : nil,
                               insets: insets, animate: !reduceMotion, origin: ApiClient.shared.origin.absoluteString,
                               openSheet: presentSheet(_:), openQuiz: openQuiz(_:), openCommentary: { openCommentary($0, bg: bg) },
                               hasVideo: videos.has(model.items[k].verseId), openVideo: openVideo(_:),
                               openLogin: { [vid = model.items[k].verseId] in openLoginReturning(vid) }, next: { step(+1) })
            }
        case .summary:
            summary(more: { step(+1) }, close: nil).padding(EdgeInsets(top: insets.top + 60, leading: 0, bottom: insets.bottom, trailing: 0))
                .background(Bq.page)
        case .tail:
            tail.padding(EdgeInsets(top: insets.top + 60, leading: 0, bottom: insets.bottom, trailing: 0)).background(Bq.page)
        }
    }

    private func presentSheet(_ target: ShortsSheetTarget) {
        model.stopAudio()
        openedSheet = target
        sheet = target
    }

    private func openQuiz(_ verseId: Int) {
        model.stopAudio()
        quiz = QuizLaunch(entry: ShortsCopy.memorizeEntry(verseId))
    }

    /// 「🎬 해설 보기」 — 그 카드와 같은 그림으로 해설 쇼츠를 띄운다. 쇼츠의 듣기는 먼저 멈춘다
    private func openCommentary(_ verseId: Int, bg: Bool) {
        model.stopAudio()
        let item = model.items.first { $0.verseId == verseId }
        let background = bg ? ShortsBackgrounds.name(forVerse: verseId) : nil
        commentary = CommentaryShortsLaunch(verseId: verseId, reference: item?.ref ?? "", background: background)
    }

    /// 끝 카드 — 「오늘 n절을 읽었어요 · 마음에 담은 구절 k」 + 더 넘기기(더 있을 때) + 담은 구절로 퀴즈 풀기(담은 것이 있을 때)
    private func summary(more: (() -> Void)?, close: (() -> Void)?) -> some View {
        ShortsMessage(title: ShortsCopy.end, text: ShortsCopy.summary(read: model.seen.count, liked: model.likedNow.count)) {
            VStack(spacing: 8) {
                if let more { Button(ShortsCopy.more, action: more).buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("shorts.more") }
                if let v = model.likedNow.last {
                    if more == nil {
                        Button(ShortsCopy.quizLiked) { openQuiz(v) }.buttonStyle(PrimaryButtonStyle())
                    } else {
                        Button(ShortsCopy.quizLiked) { openQuiz(v) }.buttonStyle(SecondaryButtonStyle())
                    }
                }
                if let close { Button(ShortsCopy.close, action: close).buttonStyle(SecondaryButtonStyle()) }
            }
        }
    }

    /// 묶음 끝 — 다 봤어요(끝 카드) · 다음 묶음 실패 · 받는 중
    @ViewBuilder private var tail: some View {
        if let e = model.moreError {
            ShortsMessage(title: "다음 말씀을 불러오지 못했어요", text: e) {
                Button("다시 시도") { Task { await model.retryMore() } }.buttonStyle(PrimaryButtonStyle())
            }
        } else if model.loadingMore {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            summary(more: nil, close: close)
        }
    }
}

/// 세로 넘김 — iOS 16 에는 ScrollView 페이징(17+)이 없어 끌기로 한 장씩 넘긴다. 보이는 장 앞뒤 하나씩만 그린다.
/// 왼쪽 끝(30pt 안)에서 오른쪽으로 밀면 닫는다(뒤로 가기). VoiceOver 는 세 손가락 쓸기로 넘긴다.
struct ShortsPager<Content: View>: View {
    let count: Int
    @Binding var index: Int
    let animate: Bool
    let onEdgeBack: () -> Void
    let next: () -> Void
    let previous: () -> Void
    @ViewBuilder let content: (Int) -> Content
    @State private var drag: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let h = max(geo.size.height, 1)
            ZStack(alignment: .top) {
                if count > 0 {
                    let cur = min(max(index, 0), count - 1)
                    ForEach(max(0, cur - 1)...min(count - 1, cur + 1), id: \.self) { i in
                        content(i)
                            .frame(width: geo.size.width, height: h)
                            .clipped()
                            .offset(y: CGFloat(i - cur) * h + drag)
                            .accessibilityHidden(i != cur)
                    }
                }
            }
            .frame(width: geo.size.width, height: h, alignment: .top)
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 14)
                    .onChanged { v in
                        let dx = v.translation.width, dy = v.translation.height
                        guard abs(dy) > abs(dx) else { return }
                        // 처음·끝에서는 덜 따라온다
                        drag = (index == 0 && dy > 0) || (index >= count - 1 && dy < 0) ? dy / 3 : dy
                    }
                    .onEnded { v in
                        let dx = v.translation.width, dy = v.translation.height
                        if v.startLocation.x < 30 && dx > 80 && abs(dx) > abs(dy) * 1.5 { drag = 0; onEdgeBack(); return }
                        let p = v.predictedEndTranslation.height
                        var target = index
                        if (dy < -h * 0.18 || p < -h * 0.45) && index < count - 1 { target += 1 }
                        else if (dy > h * 0.18 || p > h * 0.45) && index > 0 { target -= 1 }
                        withAnimation(animate ? .interactiveSpring(response: 0.32, dampingFraction: 0.9) : nil) {
                            index = target
                            drag = 0
                        }
                    }
            )
        }
        .accessibilityScrollAction { edge in
            switch edge {
            case .bottom: next()
            case .top: previous()
            default: break
            }
        }
    }
}

/// 맨 위 줄 — ✕ · 진행 막대(오늘의 말씀 n/10) · 출처 표지. 그림 위에서는 반투명 흰색
private struct ShortsTopBar: View {
    @ObservedObject var model: ShortsModel
    let page: Int
    let onBg: Bool
    let close: () -> Void
    /// 전환 줄(ShortsHeader)이 ✕ 를 들고 있으면 여기선 빼고 진행 막대만
    var showClose = true

    var body: some View {
        let kind = model.pages.kind(page)
        let index: Int? = { if case .item(let k) = kind { return k }; return nil }()
        let item = index.flatMap { model.items.indices.contains($0) ? model.items[$0] : nil }
        let bgNow = onBg && item != nil
        let ink: Color = bgNow ? .white.opacity(0.92) : Bq.body
        HStack(spacing: 10) {
            if showClose { ShortsCloseButton(onBg: bgNow, action: close) }
            if let k = index, k < ShortsPages.today {
                let n = k + 1
                let total = min(ShortsPages.today, model.items.count)
                HStack(spacing: 3) {
                    ForEach(0..<total, id: \.self) { i in
                        Capsule().fill(ink.opacity(i < n ? 0.95 : 0.35)).frame(height: 4)
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(ShortsCopy.progress(n))
            } else {
                Spacer(minLength: 0)
            }
            // 전환 줄이 있으면 표지는 그 줄(ShortsHeader)이 든다
            if showClose, let label = item.flatMap({ ShortsCopy.sourceLabel($0.source) }) {
                ShortsSourceBadge(label: label, onBg: bgNow)
            }
        }
        .padding(.leading, showClose ? 8 : 16).padding(.trailing, 16).padding(.top, showClose ? 8 : 6)
    }
}

/// 출처 표지 알약 — 그림 위 흰 0.22, 아니면 옅은 판(안드로이드 Shorts.kt TopBar)
struct ShortsSourceBadge: View {
    let label: String
    let onBg: Bool
    var body: some View {
        Text(label).font(.footnote.weight(.semibold)).foregroundStyle(onBg ? Color.white.opacity(0.92) : Bq.body)
            .lineLimit(1).truncationMode(.tail)
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background(onBg ? Color.white.opacity(0.22) : Bq.softPanel, in: Capsule())
    }
}

struct ShortsCloseButton: View {
    let onBg: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text("✕").font(.body.weight(.bold))
                .foregroundStyle(onBg ? Color.white : Bq.body)
                .frame(width: ShortsLook.topControl, height: ShortsLook.topControl)
                .background(onBg ? Color.black.opacity(ShortsLook.closeAlpha) : Bq.softPanel, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ShortsCopy.close)
        .accessibilityIdentifier("shorts.close")
    }
}

private struct HeartAt: Equatable { let id = UUID(); let point: CGPoint }

/// 한 절 한 장
private struct ShortsPageView: View {
    let item: ShortsItem
    let current: Bool
    @ObservedObject var model: ShortsModel
    let background: String?
    let insets: EdgeInsets
    let animate: Bool
    let origin: String
    let openSheet: (ShortsSheetTarget) -> Void
    let openQuiz: (Int) -> Void
    let openCommentary: (Int) -> Void
    /// 이 절의 영상이 영상 목록에 있는가 — 있으면 「🎬 해설 보기」 옆에 「▶ 영상 해설」
    var hasVideo = false
    var openVideo: (Int) -> Void = { _ in }
    let openLogin: () -> Void
    let next: () -> Void
    @ObservedObject private var narrator = Narrator.shared
    @State private var heart: HeartAt?

    var body: some View {
        let onBg = background != nil
        let ink: Color = onBg ? .white : Bq.title
        let soft: Color = onBg ? .white.opacity(0.88) : Bq.muted
        ZStack(alignment: .topLeading) {
            if let name = background {
                GeometryReader { g in
                    Image(name).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped()
                }
                .accessibilityHidden(true)
                LinearGradient(stops: ShortsLook.scrim.map { Gradient.Stop(color: .black.opacity($0.alpha), location: $0.at) }, startPoint: .top, endPoint: .bottom)
                VStack(spacing: 0) {
                    LinearGradient(stops: ShortsLook.topScrim.map { Gradient.Stop(color: .black.opacity($0.alpha), location: $0.at) }, startPoint: .top, endPoint: .bottom)
                        .frame(height: insets.top + ShortsLook.topScrimHeight)
                    Spacer(minLength: 0)
                }
            } else {
                Bq.page
            }
            // 2026-11-29 사용자 지시(안드로이드 1.1.22): 본문은 맨 위 줄 바로 아래부터, 스크롤 없이 한 화면에 — 남는 높이에 맞춰 글자 크기를 줄인다
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(item.ref).font(.body.weight(.bold)).foregroundStyle(soft)
                        ShortsFittedVerse(text: item.text, color: ink)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(ShortsCopy.pageDescription(item))
                    .accessibilityAction(named: item.liked ? "좋아요 취소" : "좋아요") { Task { await model.toggleLike(item.verseId) } }
                    .accessibilityAction(named: "다음 구절", next)
                    // 퀴즈 · 해설 쇼츠 — 한 줄에 안 들어가면 두 줄로
                    // 「▶ 영상 해설」은 「🎬 해설 보기」 옆(영상 목록에 그 절이 있을 때만)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            memorizeButton(onBg: onBg)
                            commentaryButton(onBg: onBg)
                            if hasVideo { videoButton(onBg: onBg) }
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            memorizeButton(onBg: onBg)
                            HStack(spacing: 8) {
                                commentaryButton(onBg: onBg)
                                if hasVideo { videoButton(onBg: onBg) }
                            }
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            memorizeButton(onBg: onBg)
                            commentaryButton(onBg: onBg)
                            if hasVideo { videoButton(onBg: onBg) }
                        }
                    }
                    if current { notes(onBg: onBg) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                sideButtons(onBg: onBg)
                    .padding(.bottom, 8)
            }
            .padding(EdgeInsets(top: insets.top + ShortsLook.topControl + 16, leading: 20, bottom: insets.bottom + 24, trailing: 12))
            if let h = heart {
                ShortsHeartBurst(at: h.point, animate: animate) { if heart == h { heart = nil } }
                    .id(h.id)
            }
        }
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture(count: 2).onEnded { v in
            // 두 번 두드리면 좋아요 — 이미 누른 절은 취소하지 않고 하트만 피운다
            if model.likeByDoubleTap(item.verseId, send: { work in Task { await work() } }) {
                heart = HeartAt(point: v.location)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        })
    }

    private func memorizeButton(onBg: Bool) -> some View {
        Button { openQuiz(item.verseId) } label: {
            Text("✏️ \(ShortsCopy.memorize)").font(.body.weight(.bold))
                .foregroundStyle(onBg ? Bq.rgb(ShortsLook.primaryPillInk) : Bq.onAccent)
                .padding(.horizontal, 20).padding(.vertical, 12)
                .frame(minHeight: 44)
                .background(onBg ? Color.white.opacity(0.92) : Bq.accent, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("shorts.memorize")
    }

    /// 「🎬 해설 보기」 — 저장된 해설로 쇼츠식 화면(해설이 없는 절도 단추는 둔다)
    private func commentaryButton(onBg: Bool) -> some View {
        let ink: Color = onBg ? Color.white : Bq.body
        let fill: Color = onBg ? Color.black.opacity(ShortsLook.buttonAlpha) : Bq.softPanel
        return Button { openCommentary(item.verseId) } label: {
            Text(CommentaryShortsCopy.button).font(.body.weight(.bold))
                .foregroundStyle(ink)
                .padding(.horizontal, 20).padding(.vertical, 12)
                .frame(minHeight: 44)
                .background(fill, in: Capsule())
                .fixedSize()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(CommentaryShortsCopy.buttonLabel)
        .accessibilityIdentifier("shorts.commentary")
    }

    /// 「▶ 영상 해설」 — 「영상」 피드로 바꾸고 이 절의 영상부터
    private func videoButton(onBg: Bool) -> some View {
        let ink: Color = onBg ? Color.white : Bq.body
        let fill: Color = onBg ? Color.black.opacity(ShortsLook.buttonAlpha) : Bq.softPanel
        return Button { openVideo(item.verseId) } label: {
            Text(ShortsVideoCopy.pill).font(.body.weight(.bold))
                .foregroundStyle(ink)
                .padding(.horizontal, 20).padding(.vertical, 12)
                .frame(minHeight: 44)
                .background(fill, in: Capsule())
                .fixedSize()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ShortsVideoCopy.pillLabel)
        .accessibilityIdentifier("shorts.video.open")
    }

    @ViewBuilder private func notes(onBg: Bool) -> some View {
        let warn: Color = onBg ? Bq.rgb(0xFDE68A) : Bq.amberFg
        if model.loginPrompt {
            VStack(alignment: .leading, spacing: 8) {
                Text(ShortsCopy.login).font(.body).foregroundStyle(onBg ? Color.white : Bq.body)
                Button("로그인하기") { model.dismissNotice(); openLogin() }
                    .buttonStyle(PrimaryButtonStyle()).frame(maxWidth: 200)
            }
        }
        if let n = model.notice { Text(n).font(.body).foregroundStyle(warn) }
        if model.audioVerse == item.verseId, narrator.failedVerse == item.verseId {
            Text(ShortsCopy.audioFailed).font(.body).foregroundStyle(warn)
        }
    }

    private func sideButtons(onBg: Bool) -> some View {
        let playing = model.audioVerse == item.verseId && narrator.current == item.verseId
        return VStack(spacing: 14) {
            ShortsSideButton(glyph: item.liked ? "♥" : "♡", label: "\(item.likeCount)", description: ShortsCopy.likeDescription(item.likeCount, liked: item.liked),
                             onBg: onBg, highlight: item.liked) { Task { await model.toggleLike(item.verseId) } }
                .accessibilityIdentifier("shorts.like")
            ShortsSideButton(glyph: "💬", label: "\(item.noteCount)", description: ShortsCopy.notesDescription(item.noteCount), onBg: onBg) {
                openSheet(ShortsSheetTarget(kind: .notes, verseId: item.verseId))
            }
            // 「🌱 해설」 옆 단추는 뺐다(12-10 사용자) — 해설은 아래 「🎬 해설 보기」와 그 끝 화면 「해설 전문 보기」로 연다
            ShortsSideButton(glyph: playing ? "■" : "🔈", label: playing ? "정지" : "듣기", description: ShortsCopy.audioDescription(loading: playing && narrator.loading, playing: playing), onBg: onBg) {
                model.toggleAudio(item.verseId)
            }
            .bqSwitchHidden("narration")
            // 「⋯」 — 이 구절 카드(외우기·해설·내 말로 한 줄·나눔·건네기). 안드로이드와 같이 듣기 다음, 공유 앞(Shorts.kt SideButtons)
            ShortsSideButton(glyph: ShortsCopy.moreGlyph, label: "더 보기", description: LoopCopy.verseCardMore, onBg: onBg) {
                openSheet(ShortsSheetTarget(kind: .card, verseId: item.verseId))
            }
            .accessibilityIdentifier("shorts.card")
            BqShareButton(request: .shorts(item, origin: origin, userCode: AuthModel.shared.user?.userCode)) {
                ShortsSideButtonLabel(glyph: "↗", label: "공유", onBg: onBg, highlight: false)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("공유하기")
            .accessibilityIdentifier("shorts.share")
            .bqSwitchHidden("cardShare")
        }
    }
}

/// 반투명 원 위 흰 아이콘, 숫자는 아래. 누르는 영역 52 (영상 쇼츠 ShortsVideo.swift 도 쓴다)
struct ShortsSideButton: View {
    let glyph: String
    let label: String
    let description: String
    let onBg: Bool
    var highlight = false
    let action: () -> Void
    var body: some View {
        Button(action: action) { ShortsSideButtonLabel(glyph: glyph, label: label, onBg: onBg, highlight: highlight) }
            .buttonStyle(.plain)
            .accessibilityLabel(description)
    }
}

struct ShortsSideButtonLabel: View {
    let glyph: String
    let label: String
    let onBg: Bool
    let highlight: Bool
    var body: some View {
        VStack(spacing: 2) {
            Text(glyph).font(.title3.weight(.semibold))
                .foregroundStyle(highlight ? (onBg ? Bq.rgb(0xFF7A8A) : Bq.accent) : (onBg ? Color.white : Bq.body))
                .frame(width: 52, height: 52)
                .background(onBg ? Color.black.opacity(ShortsLook.buttonAlpha) : Bq.softPanel, in: Circle())
            Text(label).font(.footnote).foregroundStyle(onBg ? Color.white : Bq.muted)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(minWidth: 56)
        .accessibilityElement(children: .ignore)
    }
}

/// 본문을 주어진 칸 안에 스크롤 없이 — 길이 기준 크기(ShortsLook.fontPt, 사용자 글자 크기 반영)에서 시작해 칸 높이에 들어갈 때까지
/// 0.5pt 눈금으로 줄인다(ShortsLook.fitPt, 바닥 10pt). 바닥에서도 넘치면 끝을 자른다.
struct ShortsFittedVerse: View {
    let text: String
    let color: Color

    static func size(_ text: String, width: CGFloat, height: CGFloat) -> CGFloat {
        let base = UIFontMetrics(forTextStyle: .title2).scaledValue(for: ShortsLook.fontPt(text.count))
        return ShortsLook.fitPt(base) { pt in ShortsLook.textHeight(text, pt: pt, width: width) <= height - 2 }
    }

    var body: some View {
        GeometryReader { g in
            let pt = Self.size(text, width: g.size.width, height: g.size.height)
            Text(text)
                .font(.custom(ShortsLook.verseFontName, fixedSize: pt))
                .lineSpacing(ShortsLook.lineSpacing(pt))
                .foregroundStyle(color)
                .frame(width: g.size.width, alignment: .topLeading)
                .frame(maxHeight: g.size.height, alignment: .topLeading)
                .clipped()
        }
    }
}

/// 두 번 두드린 자리에서 하트가 피어오른다
private struct ShortsHeartBurst: View {
    let at: CGPoint
    let animate: Bool
    let done: () -> Void
    @State private var t: CGFloat = 0

    var body: some View {
        Text("♥").font(.system(size: 80)).foregroundStyle(Bq.rgb(0xFF5A6E))
            .scaleEffect(0.6 + 0.6 * min(1, t * 2))
            .opacity(t < 0.99 ? 1 : 0)
            .position(x: at.x, y: at.y - t * 120)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                if animate { withAnimation(.easeOut(duration: 0.65)) { t = 1 } } else { t = 0.5 }
                DispatchQueue.main.asyncAfter(deadline: .now() + (animate ? 0.7 : 0.4)) { done() }
            }
    }
}

private struct ShortsMessage<Action: View>: View {
    let title: String
    let text: String
    @ViewBuilder let action: () -> Action
    var body: some View {
        VStack(spacing: 12) {
            Text(title).font(Bq.display(22, relativeTo: .title2)).foregroundStyle(Bq.title)
                .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            Text(text).font(.body).foregroundStyle(Bq.muted).multilineTextAlignment(.center)
            action()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 첫 진입 안내 — 손가락이 위로 미는 동작을 1.5초 한 번 보이고, 누르면 사라진다(안드로이드 CoachMark)
private struct ShortsCoachMarkView: View {
    let animate: Bool
    let dismiss: () -> Void
    @State private var lift: CGFloat = 0

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 12) {
                Text("☝️").font(.system(size: 56))
                    .offset(y: -lift * 140)
                    .opacity(lift < 0.85 ? 1 : max(0, 1 - (lift - 0.85) / 0.3))
                Text(ShortsCopy.hintTitle).font(Bq.display(20, relativeTo: .title3)).foregroundStyle(.white).multilineTextAlignment(.center)
                Text(ShortsCopy.hintBody).font(.body).foregroundStyle(.white.opacity(0.9)).multilineTextAlignment(.center)
                Text("화면을 누르면 시작해요").font(.footnote).foregroundStyle(.white.opacity(0.8))
            }
            .padding(32)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: dismiss)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(ShortsCopy.hintTitle). \(ShortsCopy.hintBody) 누르면 닫혀요.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { dismiss() }
        .accessibilityIdentifier("shorts.coach")
        .onAppear {
            if animate { withAnimation(.easeInOut(duration: 1.5)) { lift = 1 } } else { lift = 1 }
        }
    }
}

/// 나눔·해설 — 바닥 시트. 60% 로 올라오고 끌어올리면 거의 전체. 위로 남는 자리에 구절이 보인다
private struct ShortsSheetView: View {
    let target: ShortsSheetTarget
    let ref: String
    var text: String = ""
    var memorize: (Int) -> Void = { _ in }
    let close: () -> Void

    var body: some View {
        let head: String = {
            switch target.kind {
            case .notes: return "이 말씀의 나눔"
            case .deeper: return "말씀 더 깊이"
            case .card: return LoopCopy.verseCardMore
            }
        }()
        let title = head + (ref.isEmpty ? "" : " · \(ref)")
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(Bq.display(19, relativeTo: .headline)).foregroundStyle(Bq.title).lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: close) {
                    Text("✕").font(.body).foregroundStyle(Bq.muted).frame(width: 44, height: 44)
                }
                .accessibilityLabel("닫기")
            }
            ScrollView {
                switch target.kind {
                case .notes: VerseNotesCardView(verseId: target.verseId, autoload: true).bqSwitchNote("groupPosts")
                case .deeper: DeeperCardView(verseId: target.verseId)
                case .card: VerseCardBody(target: VerseCardTarget(verseId: target.verseId, reference: ref, text: text), memorize: memorize)
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.horizontal, 16).padding(.top, 12)
        .background(Bq.page.ignoresSafeArea())
        .presentationDetents([.fraction(0.6), .large])
        .presentationDragIndicator(.visible)
    }
}

/// 홈 표지 카드 — 12-18 시안 C(아래 card). 피드는 미리 받아 둔다. 쇼츠가 꺼진 배포(503 shorts_off)면 카드를 숨긴다.
struct ShortsCoverCard: View {
    let onOpen: () -> Void
    @State private var outcome: ShortsCover.Outcome?
    /// 보이는 구절 — 이 실행에서 받은 것 → 기기에 저장한 지난 구절. 한 번 그리면 바꾸지 않는다(12-15 사용자 신고 2차)
    @State private var verse: Int? = ShortsCover.lastVerse()
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        // 꺼져 자식이 없어도 task 가 돌도록 늘 있는 빈 칸에 붙인다
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(width: 0, height: 0).task {
                guard outcome == nil else { return }
                let o = await ShortsCover.load()
                if case .cover(let c) = o { ShortsCover.saveVerse(c.verseId) }
                verse = ShortsCover.keepShown(verse, { if case .cover(let c) = o { return c.verseId }; return nil }())
                outcome = o
            }
            if outcome != .off { card }
        }
    }

    /// 12-18 사용자 시안 C — 선명한 하늘→청록 바탕, 왼쪽 끝 만화풍 예수님 사진 카드(노란 테두리·빨간 재생 점), 배지·제목·설명.
    /// 그림은 앱에 든 한 장이라 기다림·깜박임이 없다. 대비 높이기·투명도 줄이기를 켠 기기는 짙은 파랑 한 색. 안드로이드 ShortsCoverStyle 과 같은 값
    private var card: some View {
        let plain = contrast == .increased || reduceTransparency
        let start = Color(red: 0x0A / 255.0, green: 0x6A / 255.0, blue: 0xE0 / 255.0)
        let end = Color(red: 0x00 / 255.0, green: 0x97 / 255.0, blue: 0x7F / 255.0)
        let deep = Color(red: 0x0B / 255.0, green: 0x3F / 255.0, blue: 0x8A / 255.0)
        let yellow = Color(red: 0xFF / 255.0, green: 0xEC / 255.0, blue: 0x78 / 255.0)
        let badgeInk = Color(red: 0x00 / 255.0, green: 0x5A / 255.0, blue: 0xA0 / 255.0)
        let label = ShortsCopy.coverTitle + " — " + ShortsCopy.coverText
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let photo = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button(action: onOpen) {
            HStack(spacing: 12) {
                Image("ShortsCoverJesus").resizable().scaledToFill()
                    .frame(width: 72, height: 72)
                    .clipShape(photo)
                    .overlay(photo.stroke(yellow, lineWidth: 3))
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "play.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 22, height: 22).background(Circle().fill(Color(red: 1, green: 0x3B / 255.0, blue: 0x30 / 255.0)))
                            .offset(x: 4, y: 4)
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text(ShortsCopy.coverBadge).font(.caption.weight(.bold)).foregroundStyle(badgeInk)
                        .padding(.horizontal, 8).padding(.vertical, 1).background(Capsule().fill(yellow))
                    Text(ShortsCopy.coverTitle).font(Bq.display(19, relativeTo: .headline)).foregroundStyle(.white)
                    Text(ShortsCopy.coverText).font(.body.weight(.medium)).foregroundStyle(.white.opacity(0.95))
                }
                Spacer(minLength: 0)
                Text("→").font(.body.weight(.bold)).foregroundStyle(start)
                    .frame(width: 32, height: 32).background(Circle().fill(.white))
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(plain ? AnyShapeStyle(deep) : AnyShapeStyle(LinearGradient(colors: [start, end], startPoint: .leading, endPoint: .trailing)))
            .clipShape(shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("home.shorts")
    }
}
