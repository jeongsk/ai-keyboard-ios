#!/usr/bin/env python3
"""평가 단어 만들기: python3 -I tools/make_eval.py <araso>/Sources/ArasoCore/Data <ko_full.txt> <출력 폴더>

ko5000.tsv: korean_vocabulary(자막 빈도순)에서 2음절 이상 완성형 한글 상위 5,000개와 두벌식 키.
ko_single_1_200.tsv / ko_single_201_400.tsv: 홀로 쓰인 한 음절(자막 빈도순, 흔한 영어·약어 제외)과 키.
en5000.txt: SCOWL level 35 이하, a-z 소문자만, 2글자 이상에서 seed 1 표본 5,000개.
en_all35.txt: 같은 조건 전체(저장소에 넣지 않는 전수 측정용).
"""
import random, re, sys

data, subtitles, out = sys.argv[1], sys.argv[2], sys.argv[3]

CHO = "r R s e E f a q Q t T d w W c z x v g".split()
JUNG = "k o i O j p u P h hk ho hl y n nj np nl b m ml l".split()
JONG = [""] + "r R rt s sw sg e f fr fa fq ft fx fv fg a q qt t T d w c z x v g".split()

def keys(word):
    out = ""
    for ch in word:
        v = ord(ch) - 0xAC00
        out += CHO[v // 588] + JUNG[v // 28 % 21] + JONG[v % 28]
    return out

ko = []
with open(f"{data}/korean_vocabulary.txt", encoding="utf-8") as f:
    for line in f:
        word, count = line.rstrip("\n").split("\t")
        if re.fullmatch("[가-힣]{2,}", word):
            ko.append((-int(count), len(ko), word))
ko.sort()
with open(f"{out}/ko5000.tsv", "w", encoding="utf-8") as f:
    for _, _, word in ko[:5000]:
        f.write(f"{word}\t{keys(word)}\n")

# 홀로 쓰인 한 음절: 자막 빈도순. 흔한 영어(SCOWL 20 이하)·약어와 키가 겹치는 것은 뺀다.
def singles(path, separator):
    with open(path, encoding="utf-8") as f:
        rows = (line.rstrip("\n").split(separator) for line in f)
        return {r[0]: int(r[1]) for r in rows if len(r) == 2 and re.fullmatch("[가-힣]", r[0])}

written = singles(f"{data}/korean_words.txt", "\t")
spoken = {w: c for w, c in singles(subtitles, " ").items() if w in written or c >= 100}
with open(f"{data}/english_acronyms.txt") as f:
    acronyms = set(f.read().split())
common = {}
with open(f"{data}/english_words.txt", encoding="utf-8") as f:
    for line in f:
        w, level = line.rstrip("\n").split("\t")
        if int(level) <= 20:
            common[w.lower().replace("'", "")] = True
ranked = [w for w in sorted(spoken, key=lambda w: (-spoken[w], w))
          if keys(w).lower() not in common and keys(w).upper() not in acronyms]
for name, part in (("ko_single_1_200.tsv", ranked[:200]), ("ko_single_201_400.tsv", ranked[200:400])):
    with open(f"{out}/{name}", "w", encoding="utf-8") as f:
        for w in part:
            f.write(f"{w}\t{keys(w)}\n")

with open(f"{data}/english_words.txt", encoding="utf-8") as f:
    rows = (line.rstrip("\n").split("\t") for line in f)
    en = sorted({w for w, level in rows if int(level) <= 35 and re.fullmatch("[a-z]{2,}", w)})
for name, words in (("en5000.txt", sorted(random.Random(1).sample(en, 5000))), ("en_all35.txt", en)):
    with open(f"{out}/{name}", "w") as f:
        f.write("".join(w + "\n" for w in words))
print("ko", len(ko), "en", len(en))
