# AI 키보드

한/영 키를 누르는 걸 잊어도 되는 iPhone 키보드입니다. `dkssud`를 치고 스페이스를 누르면 `안녕`으로 바뀝니다.

[소개 페이지에서 직접 쳐 보기](https://jeongsk.github.io/ai-keyboard-ios/)

<p>
  <img src="site/images/light.png" width="220" alt="밝은 화면의 두벌식 자판">
  <img src="site/images/dark.png" width="220" alt="어두운 화면의 두벌식 자판">
  <img src="site/images/converted.png" width="220" alt="Gksrmf가 한글로 바뀐 화면">
</p>

> 개발 중인 개인 프로젝트입니다. 이름과 달리 **AI 기능은 아직 없습니다.** App Store에 없으므로 직접 빌드해야 합니다.

## 지금 되는 것

- 순정에 가까운 두벌식, 영문, 숫자, 기호 자판(밝은 화면, 어두운 화면)
- 스페이스나 문장부호를 칠 때 한/영 자동 변환: `dkssud` → `안녕`, `ㅗ디ㅣㅐ` → `hello`
- 바뀐 직후 지우기를 누르면 친 그대로 되돌리고, 그 단어는 다시 바꾸지 않음
- 키 확대 표시, 키 소리와 진동, 길게 눌러 지우기, 스페이스를 누른 채 커서 이동

## 예정

| 단계 | 내용 |
|---|---|
| 2 (개발 중) | 단어 추천, 오타 교정, 사용자 사전 |
| 3 | AI로 다듬기, 말투 바꾸기, 번역(Apple Intelligence, OpenRouter) |
| 4 | 답장 제안, 받아쓰기, 자주 쓰는 문구, 클립보드 |

자세한 결정과 실기기 측정 결과는 [docs/spec.md](docs/spec.md)에 있습니다.

## 한/영 판별 시험 결과

앞 단어 정보 없이 한 단어씩 판별한 결과입니다. `swift test`로 다시 확인할 수 있습니다.

| 시험 | 결과 |
|---|---|
| 영문 자판에서 친 한국어 단어를 한글로 변환 | 4,997 / 5,000 |
| 영문 자판에서 친 영어 단어를 잘못 변환 | 0 / 5,000 |
| 한글 자판에서 친 영어 단어(4글자 이상)를 복원 | 4,901 / 4,931 |

시험 단어는 판별에 쓰는 단어 목록과 출처가 같아서, 실제로 쓸 때의 정확도는 이보다 낮을 수 있습니다. 짧은 약어에는 약합니다. 약어 48개 중 6개(`dns` `tls` `sms` `cmd` `dir` `fn`)는 한글로 잘못 바뀝니다.

## 빌드

iOS 27 SDK가 포함된 Xcode와 [XcodeGen](https://github.com/yonaskolb/XcodeGen)이 필요합니다. iOS 27 이상 iPhone의 세로 화면만 지원합니다.

```sh
git clone https://github.com/jeongsk/ai-keyboard-ios.git
cd ai-keyboard-ios
xcodegen generate
open AIKeyboard.xcodeproj
```

실기기에 설치하려면 먼저 다음을 본인 것으로 바꾸고 `xcodegen generate`를 다시 실행합니다.

- `project.yml`의 `DEVELOPMENT_TEAM`과 `com.anpigon.aikeyboard`로 시작하는 번들 ID
- `project.yml`과 `App/SharedSettings.swift`의 App Group `group.com.anpigon.aikeyboard`

설치한 뒤 **설정 › 일반 › 키보드 › 키보드 › 새로운 키보드 추가**에서 ‘AI 키보드’를 고릅니다. 진동과 예외 단어 저장에는 ‘전체 접근 허용’이 필요합니다. 입력할 때 지구본 키를 길게 눌러 전환합니다.

## 구조

| 폴더 | 내용 |
|---|---|
| `App` | 설정 앱 |
| `Keyboard` | 키보드 확장 |
| `Packages/KeyboardCore` | 한글 조합과 입력 상태 |
| `Packages/LanguageDetector` | 한/영 판별 |
| `UITests` | 화면 시험 |
| `probe` | 키보드 확장에서 무엇이 되는지 재는 시험용 앱 |
| `site` | 소개 페이지 |

패키지 시험은 각 폴더에서 실행합니다.

```sh
(cd Packages/KeyboardCore && swift test)
(cd Packages/LanguageDetector && swift test)
```

## 개인정보

한/영 판별은 기기 안에서만 합니다. 키보드에는 네트워크를 쓰는 코드가 없고, 입력한 글을 로그나 파일에 남기지 않습니다. 친 글 가운데 저장하는 것은 자동 변환을 되돌린 예외 단어뿐이며 앱에서 지울 수 있습니다. 3단계의 외부 AI 기능이 들어가면 이 내용도 바뀝니다.

## 라이선스

직접 작성한 코드는 [MIT](LICENSE)입니다. 한/영 판별 코드는 [Araso](https://github.com/nyttastudio/araso)(MIT)에서 옮겨 줄인 것입니다.

`Packages/LanguageDetector`의 단어 데이터와 시험 자료는 MIT가 아닙니다. SCOWL, FrequencyWords(CC BY-SA 4.0), Tatoeba(CC BY 2.0 FR) 등 각 자료의 조건을 따릅니다. [THIRD_PARTY_NOTICES.md](Packages/LanguageDetector/THIRD_PARTY_NOTICES.md)를 확인해 주세요.

Apple과 관련이 없는 프로젝트입니다.
