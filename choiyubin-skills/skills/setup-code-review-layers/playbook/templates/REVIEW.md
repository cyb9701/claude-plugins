# 리뷰 지침

리뷰에만 쓰는 규칙이다. 코드가 따를 규칙은 `CLAUDE.md`에 있다.

## Important의 뜻

- Important는 동작을 깨는 것, 데이터를 노출하는 것, 되돌리기를 막는 것에만 쓴다.
- 스타일, 이름, 리팩터링 제안은 Nit까지만 쓴다.

## Nit 상한

- Nit은 리뷰마다 5개까지 보고한다.

## 보고하지 않을 것

- `scripts/check.sh`가 이미 검사하는 것: lint, format, 타입 오류
- 생성 파일: `dist/`, `build/`, `*.g.dart`, `*.freezed.dart`, `*.generated.*`
- lock 파일: `package-lock.json`, `pnpm-lock.yaml`, `yarn.lock`, `pubspec.lock`

## 항상 검사할 것

- 아직 없다. 같은 지적이 반복되면 여기에 옮긴다.

## 언어

- 지적의 본문은 한국어로 쓴다. 코드 식별자, 명령어, 파일 경로, 인용한 코드는 원래 표기를 쓴다.
- 지적의 첫 단어는 영어 그대로 쓴다: `Important:`, `Nit (optional):`, `Pre-existing (...)`. Code Review workflow 가 이 단어로 지적 수를 세고 리뷰 round 상한을 정한다.

## 근거

- 동작에 대한 주장은 소스의 `file:line` 근거가 있을 때만 보고한다. 이름만 보고 추론하지 않는다.
