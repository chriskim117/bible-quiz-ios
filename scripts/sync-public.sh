#!/usr/bin/env bash
# 비공개 저장소의 mobile/ios 를 공개 빌드 저장소(chriskim117/bible-quiz-ios)로 옮긴다.
# 사본 디렉터리: ~/bible-quiz-artifacts/ios-public (git clone). 비밀값은 이 폴더에 두지 않는다.
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
DST="${IOS_PUBLIC_DIR:-$HOME/bible-quiz-artifacts/ios-public}"
REPO="${IOS_PUBLIC_REPO:-chriskim117/bible-quiz-ios}"
# 작업 브랜치 검증: IOS_PUBLIC_BRANCH=parity-m2 처럼 주면 공개 저장소의 그 브랜치에 올리고 CI 를 손으로 띄운다(main 은 그대로).
BRANCH="${IOS_PUBLIC_BRANCH:-main}"
[ -d "$DST/.git" ] || git clone "git@github.com:$REPO.git" "$DST"
git -C "$DST" fetch -q origin
git -C "$DST" checkout -q -B "$BRANCH" origin/main
# 비밀 같은 파일이 섞이지 않았는지 먼저 본다
if grep -rIlE --exclude=sync-public.sh '(BEGIN [A-Z ]*PRIVATE KEY|sk_live|AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{20,})' "$SRC" ; then
  echo "비밀값처럼 보이는 파일이 있어 멈춘다" >&2; exit 1
fi
rsync -a --delete --exclude .git --exclude build --exclude '*.xcodeproj' "$SRC/" "$DST/"
cd "$DST"
git add -A
if git diff --cached --quiet && [ "$BRANCH" = main ]; then echo "바뀐 것 없음"; exit 0; fi
SHA=$(git -C "$SRC" rev-parse --short HEAD)
git commit -q --allow-empty -m "sync: 비공개 원본 ${SHA} 의 mobile/ios"
if [ "$BRANCH" = main ]; then
  git push -q origin HEAD:main
else
  git push -q -f origin "HEAD:$BRANCH"
  gh workflow run ios.yml -R "$REPO" --ref "$BRANCH"
fi
git log --oneline -1
