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

## 다음 단어 표 다시 만들기

`ko_next.bin`과 `en_next.bin`은 따로 만든다. 낱말 번호가 `ko.bin`·`en.bin`의 순서라서, 위 표를 다시 만들었으면 이것도 다시 돌린다.
위 자료 폴더에 아래 파일을 이 이름으로 더 둔다.

    python3 tools/build_next.py /tmp/sg-data Sources/Suggester/Data

| 파일(받은 날 2026-12-24) | 출처 | 쓰임 | SHA-256 |
|---|---|---|---|
| chatbot.csv | github.com/songys/Chatbot_data ChatbotData.csv | 표·시험 | 287eb129695b577321c80ad397bb3c2279164d4ca577874d129fd3db5b30afe2 |
| nsmc.txt | github.com/e9t/nsmc ratings.txt | 표·시험 | 7d1d8e66323eb5a64feb2e299178f58827d8302111c434195dfeef48506e1256 |
| klue_sts.json | github.com/KLUE-benchmark/KLUE klue-sts-v1.1_train.json | 표 | 9fd1d5d3af73bd06648283be00c87d1b6f6eee90e4854f285df68d0bd5ae91d8 |
| klue_nli.json | 같은 곳 klue-nli-v1.1_train.json | 표 | 8d32e7e4ff97804a23f277fee8740f1341ac82e1c0c7b34f1be21952e4813996 |
| mnli_ko.tsv | github.com/kakaobrain/kor-nlu-datasets KorNLI/multinli.train.ko.tsv | 표 | dca5bf65597af45b139a5fbc8aa3587b612b391446475617b8faa09e5dfcd349 |
| oasst.jsonl.gz | huggingface.co/datasets/OpenAssistant/oasst1 2023-04-12_oasst_ready.messages.jsonl.gz | 표·시험 | 286a6e9a5a413b3272ae9c0b5a20d327983dea1c24342ae28cb244a6da65185c |
| wos_dev.json | KLUE wos-v1.1_dev.json | 시험만 | 36fff54197eb873fcaf825e0170c67590bb8eec966f43e9e7c31bb4da9142431 |
| mrc_dev.json | KLUE klue-mrc-v1.1_dev.json | 시험만 | b31bb073e47cdeb19f2f1bae03d916ecabf945140334c75842d6994f700d4f47 |
| tm_self.json | github.com/google-research-datasets/Taskmaster TM-1-2019/self-dialogs.json (CC BY 4.0) | 시험만 | 1e590ed0ccee279e40c2fb9e083d3b9417477c6bfe35ce5b2277167698dd858d |

고른 값은 모두 tune 글로 정했다. 넣어 봤지만 뺀 것(상위 3개 기준):

- KorNLI의 SNLI 부분: 채팅·Tatoeba에서 도움이 되지 않았다. KLUE WOS 학습 부분: 상담 대본만 외우고 다른 글은 나아지지 않았다.
- 앞 문장과 주제가 가까운 낱말 올리기(함께 나온 횟수): -1.3~+0.5%p라 표를 늘릴 만하지 않았다.
- 기기 안 Apple 모델(Mac에서 105곳): 상위 3개 적중 3곳, 한 번에 약 0.5초라 키 입력에 쓸 수 없다.
- 한 번만 나온 이음까지 담기: 영어 표가 24MB가 되고 0.3~1.5%p만 올랐다.

## 키 경계 보정 표

    python3 tools/build_keys.py     # ko.bin, en.bin에서 Sources/KeyOdds/Data/{ko,en}_keys.bin

앞 네 키(낱말 시작은 ^) 뒤에 올 키의 확률을 낮은 차수부터 섞어 담는다. 낱말 끝 표시도 셈에 넣는다. 같은 입력이면 같은 파일이 나온다. 언어마다 1MB를 넘으면 드문 문맥부터 빼며, 지금 표는 모두 들어간다(ko 588KB, en 660KB). 낱말 표를 다시 만들면 이 표도 다시 만든다.

채점은 앱이 쓰는 판정 함수와 표, 글자판 자리를 그대로 쓴다. 폴더에는 `split_next.py`가 만든 `next_eval_{chatbot,nsmc,wos,mrc,oasst,taskmaster}.txt`가 있어야 한다.

    cd tools/measure && swift run -c release touch /tmp/sg-split

## 측정

문장 ID 해시로 80%는 표, 10%는 문턱 조정(tune), 10%는 평가(eval)에 쓴다(corpus.py).

    python3 tools/split.py /tmp/sg-data /tmp/sg-split
    cd tools/measure && swift build -c release
    .build/release/measure clean|typo|complete /tmp/sg-split/eval_ko.txt ko
    python3 ../split_next.py /tmp/sg-data /tmp/sg-split       # 다음 단어 시험 글
    .build/release/measure next ko /tmp/sg-split/next_eval_chatbot.txt    # NOPREV=1이면 이전 문장을 빼고 잰다
    .build/release/measure learn ko /tmp/sg-split/next_eval_wos.txt       # 앞 절반을 배운 뒤 뒤 절반에서 전후
    .build/release/slide /tmp/sg-split/eval_ko.txt ko 8000   # 슬라이드 입력(합성 경로). 무게는 tune으로 골랐다
    .build/release/slide /tmp/sg-split/eval_en.txt en 8000
    .build/release/measure speed /tmp/sg-split/eval_ko.txt /tmp/sg-split/eval_en.txt [user]
    .build/release/measure demo ../sentences.txt
    .build/release/measure cross <ko5000.tsv> <en5000.txt>   # LanguageDetector의 Fixtures
