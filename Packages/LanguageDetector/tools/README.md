# tools

## 표 다시 만들기

    git clone https://github.com/nyttastudio/araso /tmp/araso-src
    git -C /tmp/araso-src checkout 5cee732
    mkdir -p /tmp/fw && curl -L -o /tmp/fw/ko_full.txt https://raw.githubusercontent.com/hermitdave/FrequencyWords/master/content/2018/ko/ko_full.txt
    swift tools/build_tables.swift /tmp/araso-src/Sources/ArasoCore /tmp/fw/ko_full.txt Sources/LanguageDetector/Data

입력은 위 커밋의 `Sources/ArasoCore/Data/*.txt`, Swift 원본의 음절·단어 목록, FrequencyWords `ko_full.txt`(SHA-256 a6495622eb095d1d4cf6e934199a5cb674fbba7d8179525e273e9fcd0d4ac325)의 한 음절 항목이다. 큰 txt는 이 저장소에 넣지 않는다.

## 원본 데이터 출처 (처음부터 만들 때)

아래 스크립트는 Araso 저장소의 `tools/`에 있다.

| 파일 | 출처 | 만드는 스크립트 |
|---|---|---|
| english_words.txt, english_acronyms.txt | SCOWL, http://wordlist.aspell.net | build_english_words.py, build_english_acronyms.py |
| english_spelling.txt | Webster's Second (web2), macOS `/usr/share/dict/words`와 같음 | 그대로 |
| korean_vocabulary.txt | https://github.com/hermitdave/FrequencyWords `content/2018/ko/ko_full.txt` | build_korean_vocabulary.py |
| korean_words.txt, korean_syllables.txt | https://tatoeba.org 한국어 문장 내려받기 | build_korean_words.py, build_korean_syllables.py |

## 평가와 측정

    python3 -I tools/make_eval.py /tmp/araso-src/Sources/ArasoCore/Data /tmp/fw/ko_full.txt /tmp/eval   # Fixtures의 ko5000.tsv, ko_single_*.tsv, en5000.txt
    swift test
    cd tools/bench && swift build -c release && .build/release/bench ../../Tests/LanguageDetectorTests/Fixtures

`Fixtures/original_*.tsv`는 원본 `SplittingEngine`(일본어 끔, 앞 단어 없음 / 한국어)의 `키<TAB>언어<TAB>출력`이다.
