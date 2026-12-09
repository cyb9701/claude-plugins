#!/usr/bin/env python3
"""decisions.tsv 를 최종 보고의 「찾은 문제와 고른 방법」 마크다운 표로 바꾼다.

사용자는 검사가 끝난 뒤 이 표 하나로 러너가 정한 것과 자기가 답한 것을 검토한다. 그래서 행을 줄이지 않고, 먼저 볼 행이 위에 오게 정렬한다.
러너가 손으로 옮기면 행이 많을 때 빠뜨리거나 순서를 틀리고, 셀의 `|`(파이프가 든 명령) 때문에 표가 깨진다(실측).
그래서 스크립트로 만든다.

사용: decisions-table.py <decisions.tsv>
출력: 마크다운 표(ts 열 제외), 빈 줄, "먼저 볼 것:" 목록
"""
import re
import sys

TS = re.compile(r"\d{4}-\d{2}-\d{2}T")

# 검토 순서. 앞 그룹일수록 사용자가 먼저 확인해야 한다. 같은 그룹 안은 기록한 순서를 지킨다.
# - 의도 확인 필요: 공개 API·스키마·권한을 바꾸는 수정(지금 파이프라인은 이 값을 쓰지 않지만, 예전 기록을 읽을 때를 위해 남긴다)
# - 수정 못함, FAIL: 남은 결함이다
# - 미확인: 검증하지 못한 동작이다
# - 4단계의 실행함: DEV 에 남은 변경이다(실행함·공유 위험 포함). 단계는 `4 환경`·`4 검증` 이다
# - 2e 수정함: 사용자가 고른 수정이다. 러너가 고친 방법을 확인한다
GROUPS = [
    lambda stage, result: result.startswith("수정함·의도 확인 필요"),
    lambda stage, result: result.startswith("수정 못함"),
    lambda stage, result: result.startswith("FAIL"),
    lambda stage, result: result.startswith("미확인"),
    lambda stage, result: stage.startswith("4") and result.startswith("실행함"),
    lambda stage, result: stage.startswith("2e") and result.startswith("수정함"),
]
ATTENTION = ("수정함·의도 확인 필요", "수정 못함", "FAIL")
COLUMNS = ["단계", "문제", "선택", "이유", "근거", "결과"]


def group_of(stage, result):
    for i, match in enumerate(GROUPS):
        if match(stage, result):
            return i
    return len(GROUPS)


def cell(value):
    # log-decision.sh 는 =, +, -, @ 로 시작하는 셀 앞에 ' 를 붙인다. 스프레드시트가 수식으로 읽지 않게 하는 보호라
    # 마크다운 표에는 필요 없고, 그대로 두면 `'-` 처럼 보인다(실측). 표에서는 떼어 낸다.
    if len(value) >= 2 and value[0] == "'" and value[1] in "=+-@":
        value = value[1:]
    # 마크다운 표에서 | 는 열 구분자다. 근거 칸의 `a | b` 같은 명령이 표를 깨뜨리지 않게 이스케이프한다.
    return value.replace("\\", "\\\\").replace("|", "\\|").strip()


def main():
    if len(sys.argv) != 2:
        print("사용: decisions-table.py <decisions.tsv>", file=sys.stderr)
        return 2
    try:
        with open(sys.argv[1], encoding="utf-8") as f:
            lines = [line.rstrip("\n") for line in f if line.strip()]
    except FileNotFoundError:
        print(f"decisions-table.py: 파일이 없다: {sys.argv[1]}", file=sys.stderr)
        return 1

    rows = []
    for line in lines:
        cells = line.split("\t")
        if cells[0] == "ts":
            continue
        # ts 를 뺀 6칸. ts 가 없거나 칸이 모자란 행(손으로 쓴 행)도 버리지 않고 빈칸을 채워 보이게 한다.
        if TS.match(cells[0]):
            cells = cells[1:]
        cells = (cells + [""] * 6)[:6]
        rows.append(cells)

    ordered = sorted(enumerate(rows), key=lambda item: (group_of(item[1][0], item[1][5]), item[0]))
    print("| " + " | ".join(COLUMNS) + " |")
    print("|" + "---|" * len(COLUMNS))
    for _, cells in ordered:
        print("| " + " | ".join(cell(c) for c in cells) + " |")

    attention = [cells for _, cells in ordered if cells[5].startswith(ATTENTION)]
    print()
    if attention:
        print(f"먼저 볼 것: {len(attention)}행")
        for cells in attention:
            print(f"- [{cell(cells[5])}] {cell(cells[0])} — {cell(cells[1])}")
    else:
        print("먼저 볼 것: 없음")
    print(f"전체 {len(rows)}행")
    return 0


if __name__ == "__main__":
    sys.exit(main())
