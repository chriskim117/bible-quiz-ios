#!/usr/bin/env python3
"""화면 폭 결함을 낳는 꼴을 소스에서 찾는다(2026-12-26). 맥 없이 돈다 — 공개 저장소로 옮기기 전에도, CI 에서도 돌린다.

규칙 1 (초장 화면 넘침): 「채우기」 그림(scaledToFill · contentMode: .fill · GardenRemoteImage 의 기본값)은 받은 칸보다 큰 크기를
        부모에게 알린다. 같은 줄이나 위아래 세 줄 안에서 .frame(width: 로 크기를 못박거나, .overlay / .background 안에 얹어야 한다.
규칙 2 (설정 두 칸 단추 테두리): 목록 줄의 여백을 0 으로 만들면 줄의 둥근 모서리가 줄 끝에 닿은 테두리·그림자를 깎는다.
규칙 3 (「2,027 나의 말씀」, 2026-12-29): Text("\\(year)…") 는 숫자에 천 단위 쉼표를 찍는다. 해는 Text(verbatim:) 로 쓴다.
확인하고 안전하다고 판단한 자리는 그 줄(또는 바로 윗줄)에 `layout-ok: 이유` 주석을 단다.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent / "BibleQuizNote"
FILL = re.compile(r"\.scaledToFill\(\)|contentMode:\s*\.fill|GardenRemoteImage\((?![^)]*fill:\s*false)")
FRAMED = re.compile(r"\.frame\(\s*width:")
INSIDE = re.compile(r"\.overlay\s*[({]|\.background\s*[({]")
ZERO_ROW = re.compile(r"listRowInsets\(\s*EdgeInsets\(\s*top:\s*-?0\s*,\s*leading:\s*-?0|listRowInsets\(\s*EdgeInsets\(\s*\)\s*\)")
YEAR = re.compile(r'(?:Text|Label|Button|Section|Toggle|navigationTitle)\(\s*"[^"]*\\\((?:\w+\.)*[yY]ear\)')

bad = []
for path in sorted(ROOT.rglob("*.swift")):
    lines = path.read_text(encoding="utf-8").splitlines()
    for i, line in enumerate(lines):
        code = line.split("//", 1)[0]
        ok = "layout-ok" in line or (i > 0 and "layout-ok" in lines[i - 1])
        if ok:
            continue
        m = FILL.search(code)
        if m:
            strip = lambda ls: "\n".join(l.split("//", 1)[0] for l in ls)
            # 못박는 frame 은 그림 뒤(같은 줄 뒤쪽·아래 세 줄)에, 얹는 overlay/background 는 그림 앞(위 세 줄·같은 줄 앞쪽)에 있어야 한다
            after = code[m.start():] + "\n" + strip(lines[i + 1:i + 4])
            before = strip(lines[max(0, i - 3):i]) + "\n" + code[:m.start()]
            if not FRAMED.search(after) and not INSIDE.search(before):
                bad.append(f"{path.name}:{i + 1}: 채우기 그림에 크기를 못박지 않았다(.frame(width:height:)+clipped, 또는 빈 칸 위 overlay)")
        if YEAR.search(code):
            bad.append(f"{path.name}:{i + 1}: 해에 쉼표가 찍힌다(2,027) — Text(verbatim:) 로 쓴다")
        if ZERO_ROW.search(code):
            bad.append(f"{path.name}:{i + 1}: 목록 줄 여백 0 — 줄 끝에 닿는 테두리·그림자가 깎인다")
if bad:
    print("\n".join(bad))
    print(f"\n화면 폭 린트 실패 {len(bad)}건 — 고치거나, 확인한 자리는 `layout-ok: 이유` 주석을 단다")
    sys.exit(1)
print("화면 폭 린트 통과")
