#!/usr/bin/env python3
"""화면 수명 린트(2026-12-27 P0 재발 방지) — 맥 없이 돈다. lint_layout.py 와 함께 CI 첫 단계·공개 저장소로 옮기기 전에 돌린다.

장애: 홈 퀴즈의 첫 출제를 화면의 `.task` 로 걸었는데, 실기기(iOS 27)에서 그 작업이 요청을 보내기도 전에 취소되고 다시 돌지 않았다.
모델은 「취소면 조용히 물러난다」였고 다시 부르는 곳이 없어 「문제를 준비하고 있어요」에 영영 남았다. 시뮬레이터(iOS 26)에서는 재현되지 않았다.

규칙
 1. QuizView 는 첫 출제를 화면이 취소할 수 없는 길로 건다 — 모델 생성 때 autoStart, 화면은 kick() 만 부른다.
    `.task { await model.start() }` 로 되돌리면 떨어진다.
 2. QuizModel 에 「불러오는 중」 감시(QuizWatchdog)가 있어야 한다.
 3. 취소를 따로 다루는 코드(Task.isCancelled·CancellationError)는 허용 목록의 파일에만 둔다. 새 파일에서 취소를 따로 다루려면
    「취소된 뒤 화면이 그대로 남아도 다시 받는가」를 시험으로 잠그고 이 목록에 더한다(docs/mobile/IOS-RELEASE-GATE.md 「화면 수명」).
"""
import pathlib, re, sys

SRC = pathlib.Path(__file__).resolve().parent.parent / "BibleQuizNote"
ALLOW = {"Auth.swift", "CertView.swift", "CommonBanners.swift", "GardenList.swift", "GardenView.swift", "GoldenbellView.swift",
         "GroupMeetingView.swift", "HomeView.swift", "JournalView.swift", "Narration.swift", "NewYearWordViews.swift",
         "QuizExtras.swift", "QuizView.swift"}
fails = []
quiz = (SRC / "QuizView.swift").read_text(encoding="utf-8")
if re.search(r"\.task\s*\{\s*await\s+model\.start\(\)", quiz):
    fails.append("QuizView.swift: 첫 출제를 화면 .task 로 직접 건다(.task { await model.start() }) — kick()/autoStart 로")
if "autoStart: true" not in quiz:
    fails.append("QuizView.swift: QuizModel(…, autoStart: true) 가 없다 — 화면 신호 없이도 첫 출제가 시작돼야 한다")
if "enum QuizWatchdog" not in quiz or "watch(mine)" not in quiz:
    fails.append("QuizView.swift: 「불러오는 중」 감시(QuizWatchdog · watch(mine))가 없다")
for f in sorted(SRC.glob("*.swift")):
    if f.name in ALLOW:
        continue
    text = f.read_text(encoding="utf-8")
    for n, line in enumerate(text.split("\n"), 1):
        code = line.split("//")[0]
        if "Task.isCancelled" in code or "CancellationError" in code:
            fails.append(f"{f.name}:{n}: 취소를 따로 다룬다 — 취소 뒤 「불러오는 중」에 남지 않는지 시험으로 잠그고 허용 목록에 더한다")
if fails:
    print("화면 수명 린트 실패:")
    for x in fails:
        print("  -", x)
    sys.exit(1)
print("화면 수명 린트 통과")
