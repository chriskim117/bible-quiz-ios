# 성경 퀴즈 노트 — iOS

성경 퀴즈 노트(https://biblequiznote.com)의 iOS 앱(SwiftUI)입니다. 안드로이드 네이티브판과 같은 서버 API(`play.biblequiznote.com`)를 씁니다.

- 1차 범위: 홈(교회력 절기)·빈칸 퀴즈(출제·채점)·성경 읽기·설정. 손님 모드.
- 빌드: `brew install xcodegen && xcodegen generate` 후 Xcode 로 `BibleQuizNote.xcodeproj` 를 엽니다. CI 는 `.github/workflows/ios.yml`.
- 이 저장소는 빌드용 사본입니다. 원본은 비공개 저장소의 `mobile/ios/` 이며, 고칠 때는 원본을 고치고 동기화합니다.

## 저작권

- 『성경전서 개역개정판』의 저작권은 재단법인 대한성서공회 소유이며 재단법인 대한성서공회의 허락을 받고 사용하였습니다. 앱은 본문을 내장하지 않고 서버에서 받습니다.
- 제목 글꼴 고운돋움은 SIL Open Font License 1.1 (`BibleQuizNote/Resources/Fonts/GowunDodum-OFL.txt`).
- 그 밖의 코드·아이콘은 저작권자(제이씨엘)에게 모든 권리가 있습니다. All rights reserved.
