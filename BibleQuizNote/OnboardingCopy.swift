import Foundation

/// 메뉴 첫 진입 안내 카드의 문구 — 안드로이드 OnboardingCopy.kt(웹 lib/onboarding/hints.ts HINT_COPY)와 글자 그대로 같다.
/// 안드로이드에서 화면 파일에 따로 있던 카드(성경·모임 게시판·암송·첫 결과)도 여기 모았다 — 다른 화면이 id 로 쓰게.
/// 골든벨 안내(goldenbell.guide)는 카드가 아니라 진행 순서 펼침이라 문구가 없다 — 그 화면이 `Onboarding.shared` 로 직접 판정한다.
struct OnboardingText: Equatable {
    let icon: String
    let title: String
    let body: String
}

enum OnboardingCopy {
    static func text(for h: Onboarding.Hint) -> OnboardingText? { screens[h] }

    static var screens: [Onboarding.Hint: OnboardingText] { [
        .gardenFirst: OnboardingText(icon: "🌱", title: "정원은 외운 말씀이 자라는 곳이에요",
            body: "심은 말씀은 며칠 뒤 물 줄 때가 와요. 그때 다시 맞히면 새싹, 꽃, 열매로 한 단계씩 자라요."),
        .groupStart: OnboardingText(icon: "🤝", title: "모임은 조원과 말씀을 함께 나누는 곳이에요",
            body: bqCopy("직접 모임을 만들거나, 리더가 보낸 초대 링크로 들어가요. 들어가면 나눔 게시판과 모임 시간을 함께 써요.")),
        .journeyFirst: OnboardingText(icon: "🧭", title: "여정은 한 구절을 단계별로 익히는 곳이에요",
            body: "오늘 말씀을 읽고, 풀고, 외우고, 삶에 적용하는 단계가 차례로 놓여 있어요. 단계를 마치거나 건너뛰면 표시가 바뀌어요."),
        .meadowFirst: OnboardingText(icon: "🐑", title: "초장은 함께 말씀을 걷는 친구들의 자리예요",
            body: bqCopy("아래 「친구를 초장으로 초대하기」에서 내 초대 링크를 복사해 카톡으로 보내 보세요.")),
        .journalFirst: OnboardingText(icon: "📝", title: "말씀을 읽고 든 생각을 적어 두는 곳이에요",
            body: "「새 기록」을 누르고 마음에 남은 말씀과 느낀 점, 기도를 적어 보세요. 저장한 기록은 아래 목록에서 다시 열어 볼 수 있어요."),
        .qtFirst: OnboardingText(icon: "☀️", title: "QT는 본문 하나를 천천히 묵상하는 곳이에요",
            body: "위에서부터 차례로 읽어 내려가며 적용 질문에 마음속으로 답해 보고, 마지막 기도로 마무리해 보세요."),
        .topicsFirst: OnboardingText(icon: "🔎", title: "지금 마음에 맞는 말씀을 찾아보세요",
            body: "검색 칸에 지금 마음을 한 낱말로 적어 보세요. 낱말이 떠오르지 않으면 권 이름과 장을 적어도 돼요."),
        .marksFirst: OnboardingText(icon: "🖍️", title: "색으로 절을 나눠 모아 보세요",
            body: "위의 색 단추를 누르면 그 색으로 칠한 절만 보여요. 색마다 뜻을 정해 두면 다시 찾기 쉬워요."),
        .planFirst: OnboardingText(icon: "📅", title: "통독 계획으로 성경을 꾸준히 읽어요",
            body: "기간과 범위가 다른 계획이 준비돼 있어요. 내 속도에 맞는 계획을 하나 골라 시작해 보세요."),
        .parallelFirst: OnboardingText(icon: "📖", title: "같은 절을 다른 번역과 견주어 보세요",
            body: "절마다 개역개정 본문과 다른 번역이 함께 놓여요. 뜻이 낯선 절은 다른 번역으로 읽으면 더 또렷해질 때가 있어요."),
        .statsFirst: OnboardingText(icon: "📊", title: "지금까지 걸어온 길을 모아 보는 곳이에요",
            body: bqCopy("푼 문제와 달란트, 출석이 여기 모여요. 자주 틀린 구절은 오답 노트에서 다시 풀어 보세요.")),
        .libraryFirst: OnboardingText(icon: "📚", title: "서재에서 말씀 코스를 골라 보세요",
            body: "책 한 권이 주제로 묶인 말씀 코스예요. 마음에 드는 책을 눌러 첫 구절부터 심어 보세요."),
        .meetingFirst: OnboardingText(icon: "⏰", title: "모임 시간은 함께 모였을 때 펴는 화면이에요",
            body: "모두 이 화면을 열어 두면 지금 하는 순서가 함께 보여요. 각자의 답과 기도 제목은 아래에 적어 나눠요."),
        .rankingFirst: OnboardingText(icon: "🏆", title: "랭킹은 세 갈래로 보여요",
            body: "데려온 양, 푼 퀴즈, 맺은 열매마다 순위가 따로 있어요. 로그인하면 내 숫자도 맨 위에 함께 보여요."),
        .certFirst: OnboardingText(icon: "🏅", title: "충분히 읽고 외운 뒤 도전해 보세요",
            body: "도전할 장을 성경 화면에서 먼저 몇 번 읽고 오세요. 준비되면 아래에서 장을 골라 시작해요."),
        .accessFirst: OnboardingText(icon: "🎟️", title: "이용권은 계정에 붙어요",
            body: bqCopy("지금 로그인한 계정과 이용권 만료일을 여기서 확인해요. 선물권이나 초대권 코드를 받았다면 아래 칸에 넣어 등록해요.")),
        .settingsFirst: OnboardingText(icon: "⚙️", title: "설정에서 앱을 내게 맞춰요",
            body: "밝기 모드와 글자 크기, 알림을 여기서 바꿔요. 이런 안내를 처음부터 다시 보고 싶으면 아래 「앱 사용법 다시 보기」를 눌러 보세요."),
        // 아래는 안드로이드 화면 파일(BibleScreens·Group·QuizScreen)에 있던 문구
        .bibleFirst: OnboardingText(icon: "📖", title: bqCopy("성경은 무료로 읽을 수 있어요"),
            body: "권을 고르면 장 목록이 나와요. 절 낭독은 처음엔 꺼져 있어요. 여기서 켜 두거나, 장을 읽을 때 스피커를 누르면 절을 눌러 들을 수 있어요."),
        .groupFirst: OnboardingText(icon: "🌿", title: "나눔 게시판에는 세 칸이 있어요",
            body: "아래 「나눔 게시판」을 펼치면 나와요. 「이번 달 나눔」에서 마음에 남은 말씀을 나누고, 「들어주기」에서 조원의 암송을 들어 주고, 「함께 외우기」에서 한 장을 나눠 외워요."),
        .quizRecite: OnboardingText(icon: "🗣️", title: "암송은 이렇게 해요",
            body: "막히면 아래 「다음 어절 힌트」로 어절 수의 절반까지 볼 수 있어요. 채점은 적은 글자로만 해요."),
        .quizFirstResult: OnboardingText(icon: "🎁", title: "마음에 남은 구절은 선물할 수 있어요",
            body: "「이 구절 더 보기」 › 「건네기」를 누르면 이 구절을 카드로 만들어 카톡으로 보낼 수 있어요."),
    ] }
}
