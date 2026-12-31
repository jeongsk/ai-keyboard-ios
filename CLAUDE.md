# 에이전트 안내

## 버전

- 버그 수정, 패치, 기능 추가마다 버전을 올린다. 버그 수정과 작은 개선은 끝자리(1.1.0 → 1.1.1), 기능 추가는 가운데 자리(1.1.1 → 1.2.0).
- iPhone에 설치할 때마다 빌드 번호를 올린다. 이미 설치된 번호보다 커야 한다.
- 버전과 빌드 번호는 `project.yml`의 `MARKETING_VERSION`과 `CURRENT_PROJECT_VERSION`에서만 고친다. 앱과 키보드 확장이 이 값을 함께 쓴다. 고친 뒤 `xcodegen generate`를 돌린다.
- 버전과 `CHANGELOG.md` 항목은 main에 병합하는 변경에 함께 넣는다.
- 태그와 GitHub release는 요청받았을 때만 만든다.
- 설치한 뒤에는 `xcrun devicectl device info apps`로 읽은 버전과 빌드 번호를 보고한다.

## 설치 페이지

- iPhone에 설치할 새 버전을 만들면 이 맥의 설치 페이지에도 올린다. 사용법은 `~/Library/Application Support/ios-install/USAGE.md`.
- 병합된 main으로 만들고, 올릴 때 `--expect-version`, `--expect-build`, `--expect-bundle-id`를 붙인다.
