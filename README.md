# AI 키보드

한/영 키를 누르는 걸 잊어도 되는 iPhone 키보드입니다. `dkssud`를 치고 스페이스를 누르면 `안녕`으로 바뀝니다.

[소개 페이지에서 직접 쳐 보기](https://jeongsk.github.io/ai-keyboard-ios/)

<p>
  <img src="site/images/light.png" width="220" alt="두벌식 자판 위에 추천 단어 세 개가 보이는 화면">
  <img src="site/images/dark.png" width="220" alt="어두운 화면의 자판과 추천 단어">
  <img src="site/images/converted.png" width="220" alt="Gksrmf가 한글로 바뀌고 되돌리기 칸이 뜬 화면">
</p>

> 개발 중인 개인 프로젝트입니다. AI 기능은 아직 실기기와 OpenRouter 실제 호출을 확인하지 않았습니다. App Store에 없으므로 직접 빌드해야 합니다.

## 지금 되는 것

- 순정에 가까운 두벌식, 영문, 숫자, 기호 자판(밝은 화면, 어두운 화면)
- 스페이스나 문장부호를 칠 때 한/영 자동 변환: `dkssud` → `안녕`, `ㅗ디ㅣㅐ` → `hello`
- 자판 위 추천 단어 3칸. 치는 단어를 완성하고, 단어 사이에서는 다음 단어를 추천
- 오타 자동 교정. 바꾸기 전에 바뀔 글을 추천 줄에 보여 주고, 친 그대로를 누르면 그대로 둠
- 바뀐 직후 지우기를 누르면 친 그대로 되돌리고(한/영 변환과 교정 모두), 그 단어는 다시 바꾸지 않음
- 사용자 사전: 내 단어는 고치지 않고, 줄임말은 풀어 씀. iOS의 텍스트 대치와 연락처 이름도 참고
- 지우기 키를 왼쪽으로 밀었다 떼면 커서 앞 한 줄을 지우고, ‘되돌리기’로 복구
- 지우기 키를 길게 누르면 글자를 지우다가 단어째 지움
- 키 확대 표시, 키 소리와 진동, 스페이스를 누른 채 커서 이동
- 추천 줄 왼쪽 AI 버튼: 다듬기, 말투(정중하게·친근하게·짧게), 번역(한국어→영어, 그 밖→한국어). 고른 글, 없으면 커서 앞에서 앱이 알려 주는 범위의 글(최대 4,000자)을 고침. Safari는 '전체 선택'을 키보드에 알려 주지 않아 커서 앞 일부만 고칩니다. 선택한 글을 다 읽지 못하면 바꾸지 않고 알림. 긴 글은 한두 문장씩 선택.
- AI 결과는 자판 자리에 먼저 보여 주고 ‘바꾸기’를 눌러야 바뀜. 다음 키를 치기 전까지 ‘되돌리기’로 원래 글이 돌아옴
- AI 기본 엔진은 Apple Intelligence(기기 안 처리, 지원 기기에서 켜야 함). 앱의 AI 설정에서 기능별로 OpenRouter를 고를 수 있고 본인 API 키가 필요하며 유료임. 기본 모델은 `anthropic/claude-haiku-5.5`

AI 화면 동작은 시뮬레이터에서 가짜 AI 응답으로 시험했습니다. AI 지시문은 Mac의 Apple 모델에 예문 13개를 넣어 눈으로만 확인했습니다(정식 측정 아님). 맞춤법을 놓치거나(‘몇일’을 ‘며칠’로 못 고침) 말투를 바꾸는 경우가 있었습니다(‘알려줘’ → ‘알려주세요’).

## 예정

| 단계 | 내용 |
|---|---|
| 4 (예정) | 답장 제안, 받아쓰기, 자주 쓰는 문구, 클립보드 |

자세한 결정과 실기기 측정 결과는 [docs/spec.md](docs/spec.md)에 있습니다.

## 한/영 판별 시험 결과

앞 단어 정보 없이 한 단어씩 판별한 결과입니다. `swift test`로 다시 확인할 수 있습니다.

| 시험 | 결과 |
|---|---|
| 영문 자판에서 친 한국어 단어를 한글로 변환 | 4,997 / 5,000 |
| 영문 자판에서 친 영어 단어를 잘못 변환 | 0 / 5,000 |
| 한글 자판에서 친 영어 단어(4글자 이상)를 복원 | 4,901 / 4,931 |

시험 단어는 판별에 쓰는 단어 목록과 출처가 같아서, 실제로 쓸 때의 정확도는 이보다 낮을 수 있습니다. 짧은 약어에는 약합니다. 약어 48개 중 6개(`dns` `tls` `sms` `cmd` `dir` `fn`)는 한글로 잘못 바뀝니다.

## 추천·교정 시험 결과

[Tatoeba](https://tatoeba.org) 문장을 나눠 표를 만들 때 쓰지 않은 문장으로 쟀습니다. `Packages/Suggester/tools`에서 다시 잴 수 있습니다.

| 시험 | 한국어 | 영어 |
|---|---|---|
| 바른 낱말을 자동 교정 | 4 / 7,294 | 0 / 46,515 |
| 만든 오타를 바르게 자동 교정 | 48.6% | 37.2% |
| 만든 오타를 틀리게 자동 교정 | 0.4% | 1.3% |
| 만든 오타에서 정답이 후보 3개 안 | 72.0% | 67.9% |
| 낱말을 절반 쳤을 때 정답이 후보 3개 안 | 42.2% | 64.7% |

- 한국어 4건 중 3건은 원문의 오타를 바로 고친 것이고, 1건(`국사를` → `국가를`)이 잘못 고친 것입니다. 이 문장들에서 발견한 문제 하나를 규칙으로 고친 뒤 다시 잰 값입니다.
- 오타는 이웃 키, 빠진 키, 두 번 눌린 키, 순서 바뀜 등을 프로그램으로 만든 것이라 실제 오타와 다를 수 있습니다.
- 오타의 절반 넘게는 자동으로 고치지 못합니다. 두 키 이하는 고치지 않고, `기다릴께`처럼 규칙이 놓치는 것도 있습니다.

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
- `project.yml`, `App/SharedSettings.swift`, `App/KeychainStore.swift`의 App Group `group.com.anpigon.aikeyboard`

설치한 뒤 **설정 › 일반 › 키보드 › 키보드 › 새로운 키보드 추가**에서 ‘AI 키보드’를 고릅니다. 진동, 키보드가 예외 단어와 자주 쓰는 단어를 저장하는 데, OpenRouter를 쓰는 AI 기능에는 ‘전체 접근 허용’이 필요합니다. 입력할 때 지구본 키를 길게 눌러 전환합니다.

## 구조

| 폴더 | 내용 |
|---|---|
| `App` | 설정 앱 |
| `Keyboard` | 키보드 확장 |
| `Packages/KeyboardCore` | 한글 조합과 입력 상태 |
| `Packages/LanguageDetector` | 한/영 판별 |
| `Packages/Suggester` | 단어 추천과 오타 교정 |
| `Packages/AIText` | AI 글 다듬기·말투·번역과 OpenRouter 요청 |
| `UITests` | 화면 시험 |
| `probe` | 키보드 확장에서 무엇이 되는지 재는 시험용 앱 |
| `site` | 소개 페이지 |

패키지 시험은 각 폴더에서 실행합니다.

```sh
(cd Packages/KeyboardCore && swift test)
(cd Packages/LanguageDetector && swift test)
(cd Packages/Suggester && swift test)
(cd Packages/AIText && swift test)
```

## 개인정보

OpenRouter를 쓰지 않으면 판별, 추천, 교정은 모두 기기 안에서 하고 친 문장은 기기 밖으로 나가지 않습니다. 친 글과 AI 결과는 로그나 파일에 남기지 않습니다. 다만 다음은 기기 안(App Group)에 저장합니다.

| 저장하는 것 | 언제 | 지우는 법 |
|---|---|---|
| 자주 쓰는 단어와 친 횟수(2~30글자의 글자만으로 된 단어, 최대 5,000개) | **기본 켜짐** | 앱의 사용자 사전에서 끄거나, 하나씩 또는 모두 지움 |
| 사용자 사전의 단어와 줄임말 | 직접 넣었을 때 | 앱의 사용자 사전 |
| 자동 변환·교정을 되돌린 예외 단어 | 되돌렸을 때 | 앱의 예외 단어 |
| OpenRouter API 키 | 앱의 AI 설정에 넣었을 때 | 앱의 AI 설정에서 지움. 기기 Keychain에만 저장 |

자주 쓰는 단어 기억하기를 끄면 더 저장하지 않습니다. 이미 저장한 것은 지우기 전까지 파일에 남고, 추천에는 쓰지 않습니다.

iOS의 텍스트 대치와 연락처 이름도 받아 와서(`requestSupplementaryLexicon`) 추천과 교정에 씁니다. 메모리에만 두고 목록을 저장하지 않습니다. 다만 직접 친 단어는 연락처 이름과 같아도 자주 쓰는 단어에 셀 수 있습니다.

다음 칸에서는 자주 쓰는 단어와 예외 단어를 저장하지 않습니다. AI 버튼도 없습니다.

- 웹 주소, 이메일, 숫자, 전화번호 자판을 쓰는 칸
- 비밀번호처럼 가려지는 칸, 자동 교정을 끈 칸
- 앱이 칸 종류를 비밀번호, 인증번호, 아이디, 이메일, 전화번호, 카드 정보로 알려 준 칸

**앱이 칸 종류를 알려 주지 않으면 구별하지 못합니다.** 그런 칸에 친 단어는 저장될 수 있고 AI 버튼이 보일 수도 있습니다. 앱 설정에서 AI 버튼을 끌 수 있습니다.

AI 기본 엔진인 Apple Intelligence는 기기 안에서 처리하며 지원 기기에서 켜야 합니다. 앱의 AI 설정에서 기능별로 OpenRouter를 고른 경우, 그 기능을 누를 때만 고칠 글이 OpenRouter와 모델 제공사로 전송됩니다. 글을 보관하지 않는 제공사만 쓰도록 `zdr`를 요청합니다. 한쪽이 실패해도 다른 쪽으로 자동으로 넘기지 않습니다. OpenRouter 사용은 유료입니다. API 키는 기기 Keychain에만 두고 코드나 앱 번들에 넣지 않습니다.

## 라이선스

직접 작성한 코드는 [MIT](LICENSE)입니다. 한/영 판별 코드와 두벌식 조합 일부는 [Araso](https://github.com/nyttastudio/araso)(MIT)에서 옮겨 줄인 것입니다.

`Packages/LanguageDetector`와 `Packages/Suggester`의 단어 데이터와 시험 자료는 MIT가 아닙니다. SCOWL, FrequencyWords(CC BY-SA 4.0), Tatoeba(CC BY 2.0 FR) 등 각 자료의 조건을 따릅니다. [한/영 판별](Packages/LanguageDetector/THIRD_PARTY_NOTICES.md)과 [추천·교정](Packages/Suggester/THIRD_PARTY_NOTICES.md)의 출처 문서를 확인해 주세요.

Apple과 관련이 없는 프로젝트입니다.
