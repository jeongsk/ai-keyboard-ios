# tools

## 표 다시 만들기

    mkdir /tmp/sg-data && cd /tmp/sg-data
    curl -LO https://downloads.tatoeba.org/exports/per_language/kor/kor_sentences.tsv.bz2
    curl -LO https://downloads.tatoeba.org/exports/per_language/eng/eng_sentences.tsv.bz2
    bunzip2 -c kor_sentences.tsv.bz2 > kor.tsv && bunzip2 -c eng_sentences.tsv.bz2 > eng.tsv
    curl -LO https://raw.githubusercontent.com/hermitdave/FrequencyWords/master/content/2018/ko/ko_full.txt
    curl -LO https://raw.githubusercontent.com/hermitdave/FrequencyWords/master/content/2018/en/en_full.txt
    cd <패키지> && python3 tools/build_tables.py /tmp/sg-data <araso>/Sources/ArasoCore/Data/english_words.txt Sources/Suggester/Data

받은 날 2026-12-23. SHA-256:

| 파일 | SHA-256 |
|---|---|
| kor_sentences.tsv.bz2 | 7d9ac016ac2f8e557de33c2781c7fca431b3a8b141533072dd659e74ae834246 |
| eng_sentences.tsv.bz2 | 3de4dfae557e97f78f579501f465af0623981aa51bcc56254277196c7258c347 |
| ko_full.txt | a6495622eb095d1d4cf6e934199a5cb674fbba7d8179525e273e9fcd0d4ac325 |
| en_full.txt | 7fea67ab954e2c01df6c608c9826e594cf36f8823b3243554f88245fb75dc506 |

Tatoeba 내려받기 파일은 계속 갱신되므로 나중에 받으면 표와 수치가 조금 다를 수 있다.
english_words.txt는 https://github.com/nyttastudio/araso 커밋 5cee732의 것. profanity.txt는 직접 작성한 비속어 목록.

## 측정

문장 ID 해시로 80%는 표, 10%는 문턱 조정(tune), 10%는 평가(eval)에 쓴다(corpus.py).

    python3 tools/split.py /tmp/sg-data /tmp/sg-split
    cd tools/measure && swift build -c release
    .build/release/measure clean|typo|complete /tmp/sg-split/eval_ko.txt ko
    .build/release/slide /tmp/sg-split/eval_ko.txt ko 8000   # 슬라이드 입력(합성 경로). 무게는 tune으로 골랐다
    .build/release/slide /tmp/sg-split/eval_en.txt en 8000
    .build/release/measure speed /tmp/sg-split/eval_ko.txt /tmp/sg-split/eval_en.txt [user]
    .build/release/measure demo ../sentences.txt
    .build/release/measure cross <ko5000.tsv> <en5000.txt>   # LanguageDetector의 Fixtures
