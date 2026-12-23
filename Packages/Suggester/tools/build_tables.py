#!/usr/bin/env python3
"""추천·교정 표 만들기: python3 tools/build_tables.py <자료 폴더> <english_words.txt> Sources/Suggester/Data

자료 폴더: ko_full.txt, en_full.txt(FrequencyWords 2018), kor.tsv, eng.tsv(Tatoeba). english_words.txt: SCOWL(Araso Data).
Tatoeba는 train 80%만 쓴다(corpus.py). 파일 형식은 Sources/Suggester/Tables.swift 참고.
"""
import collections
import math
import os
import re
import struct
import sys

from corpus import ENGLISH, HANGUL, sentences, tokens

data, scowl_path, out = sys.argv[1:4]
here = os.path.dirname(os.path.abspath(__file__))

# 낱말로 치지 않는 Tatoeba의 예문 인물·지명(빈도가 지나치게 높다).
TATOEBA_NAMES = {"tom", "mary", "tom's", "mary's", "boston", "톰", "메리", "보스턴"}
# en_full이 줄임표를 잘라 남긴 조각.
FRAGMENTS = {"don", "doesn", "didn", "isn", "aren", "wasn", "weren", "couldn", "wouldn", "shouldn", "haven", "hasn", "hadn", "ain"}

profane_ko, profane_en, profane_en_part = [], set(), []
for line in open(os.path.join(here, "profanity.txt"), encoding="utf-8"):
    if line.startswith("#") or not line.strip():
        continue
    language, word = line.split()
    if language == "ko":
        profane_ko.append(word)
    elif word.startswith("*"):
        profane_en_part.append(word[1:])
    else:
        profane_en.add(word)


def profane(word):
    return any(p in word for p in profane_ko) or word in profane_en or any(p in word for p in profane_en_part)


CHO = "r R s e E f a q Q t T d w W c z x v g".split()
JUNG = "k o i O j p u P h hk ho hl y n nj np nl b m ml l".split()
JONG = [""] + "r R rt s sw sg e f fr fa fq ft fx fv fg a q qt t T d w c z x v g".split()


def keys(word):
    result = ""
    for ch in word:
        v = ord(ch) - 0xAC00
        result += CHO[v // 588] + JUNG[v // 28 % 21] + JONG[v % 28]
    return result


# Sources/Suggester/Spelling.swift의 규칙에 걸리는 틀린 말은 표에 넣지 않는다.
MISSPELLED = re.compile("됬|되요$|[할갈볼줄올릴을]께요$|[할갈볼]께$|^몇일|^웬지|^어의없|^않[해했돼]|^오랫만|^어떻해|^설겆이|^역활")


def full_list(name):
    with open(os.path.join(data, name), encoding="utf-8") as f:
        for line in f:
            fields = line.split()
            if len(fields) == 2:
                yield fields[0], int(fields[1])


def fnv(data_):
    h = 0x811C9DC5
    for byte in data_:
        h = ((h ^ byte) * 0x01000193) & 0xFFFFFFFF
    return h


def write_sorted(name, records):
    """records: {키 bytes: 값 bytes}. u32 개수, u32 위치들, 레코드(u8 키 길이, 키, u8 값 길이, 값)."""
    body, offsets = bytearray(), []
    head = 4 + 4 * len(records)
    for key in sorted(records):
        value = records[key]
        offsets.append(head + len(body))
        body += bytes([len(key)]) + key + bytes([len(value)]) + value
    with open(os.path.join(out, name), "wb") as f:
        f.write(struct.pack(f"<I{len(offsets)}I", len(offsets), *offsets) + body)


def write_hashes(name, words):
    hashes = sorted({fnv(w) for w in words})
    with open(os.path.join(out, name), "wb") as f:
        f.write(struct.pack(f"<{len(hashes)}I", *hashes))


# --- Tatoeba train 세기 ---
def count(path, pattern, lower):
    words, pairs, capital, upper, inner = (collections.Counter() for _ in range(5))
    for sentence in sentences(os.path.join(data, path), "train"):
        previous = None
        for i, token in enumerate(tokens(sentence)):
            if not pattern.fullmatch(token):
                previous = None
                continue
            word = token.lower() if lower else token
            words[word] += 1
            if i > 0:
                inner[word] += 1
                if token[:1].isupper():
                    capital[word] += 1
                if len(token) > 1 and token.isupper():
                    upper[word] += 1
            if previous is not None:
                pairs[previous, word] += 1
            previous = word
    return words, pairs, capital, upper, inner


ko_words, ko_pairs, *_ = count("kor.tsv", HANGUL, False)
en_words, en_pairs, en_capital, en_upper, en_inner = count("eng.tsv", ENGLISH, True)

# --- 낱말 목록 ---
ko_sub = {w: c for w, c in full_list("ko_full.txt") if HANGUL.fullmatch(w)}
en_sub = {w: c for w, c in full_list("en_full.txt") if ENGLISH.fullmatch(w) and w not in FRAGMENTS}
scowl = set()
for line in open(scowl_path, encoding="utf-8"):
    word = line.split("\t")[0].lower()
    if ENGLISH.fullmatch(word):
        scowl.add(word)


def scores(sub, written):
    """자막과 문장 빈도의 평균 확률."""
    sub_total = sum(sub.values())
    written_total = sum(c for w, c in written.items() if w not in TATOEBA_NAMES)

    def probability(word):
        t = 0 if word in TATOEBA_NAMES else written.get(word, 0)
        return (sub.get(word, 0) / sub_total + t / written_total) / 2

    return probability


def quantized(p):
    return max(1, min(65535, round((math.log(p) + 25) * 2000)))


def lexicon(language, words):
    """words: {낱말: (확률, 키, 표시)}. 앞 1·2키의 상위 낱말 위치도 함께 쓴다. 비속어는 words에 넣지 않는다."""
    records = {key.encode(): struct.pack("<H", quantized(p)) + display.encode() for p, key, display in words.values()}
    write_sorted(f"{language}.bin", records)
    top = collections.defaultdict(list)
    for index, key in enumerate(sorted(records)):
        score = struct.unpack("<H", records[key][:2])[0]
        for length in (1, 2):
            if len(key) >= length:
                top[key[:length]].append((score, index))
    write_sorted(f"{language}_top.bin",
                 {prefix: b"".join(struct.pack("<I", i) for _, i in sorted(v, key=lambda x: (-x[0], x[1]))[:8])
                  for prefix, v in top.items()})


# 한국어: 자막 5회 이상 또는 문장 2회 이상.
ko_probability = scores(ko_sub, ko_words)
ko_offer = {}
for word in set(ko_sub) | set(ko_words):
    if (ko_sub.get(word, 0) >= 5 or ko_words.get(word, 0) >= 2) and len(word) <= 12 and not MISSPELLED.search(word) \
            and word not in TATOEBA_NAMES and not profane(word):
        ko_offer[word] = (ko_probability(word), keys(word), "")
lexicon("ko", ko_offer)

# 영어: SCOWL이거나 문장 3회 이상인 낱말만 권한다(자막의 오타 방지).
en_probability = scores(en_sub, en_words)


def display(word):
    if word == "i" or word.startswith("i'"):
        return "I" + word[1:]
    if en_inner[word] >= 3 and en_upper[word] >= 0.8 * en_inner[word]:
        return word.upper()
    if en_inner[word] >= 3 and en_capital[word] >= 0.8 * en_inner[word]:
        return word[0].upper() + word[1:]
    return ""


en_offer = {}
for word in set(en_sub) | set(en_words):
    if (word in scowl or en_words.get(word, 0) >= 3) and (en_sub.get(word, 0) >= 20 or en_words.get(word, 0) >= 3) \
            and len(word) <= 24 and word not in TATOEBA_NAMES and not profane(word):
        en_offer[word] = (en_probability(word), word, display(word))
lexicon("en", en_offer)

# 있는 말(고치지 않을 말). 넓게 잡는다.
ko_known = {w for w, c in ko_sub.items() if c >= 2} | set(ko_words)
ko_known = {w for w in ko_known if not MISSPELLED.search(w)}
write_hashes("ko_known.bin", (keys(w).encode() for w in ko_known))
en_known = scowl | {w for w, c in en_words.items() if c >= 2} | {w for w, c in en_sub.items() if c >= 2000}
write_hashes("en_known.bin", (w.encode() for w in en_known))


# --- 다음 낱말: 문장에서 함께 나온 횟수 ---
def following(language, pairs, shown, least):
    grouped = collections.defaultdict(list)
    for (first, second), c in pairs.items():
        if c >= least and first not in TATOEBA_NAMES and second not in TATOEBA_NAMES and not profane(second) \
                and len(first.encode()) < 64:
            grouped[first].append((-c, second))
    records = {}
    for first, nexts in grouped.items():
        value = "\t".join(shown(w) for _, w in sorted(nexts)[:3]).encode()
        if len(value) < 256:
            records[first.encode()] = value
    write_sorted(f"{language}_next.bin", records)
    return len(records)


ko_next = following("ko", ko_pairs, lambda w: w, 2)
en_next = following("en", en_pairs, lambda w: display(w) or w, 5)
print(f"ko offer {len(ko_offer)} known {len(ko_known)} next {ko_next} / en offer {len(en_offer)} known {len(en_known)} next {en_next}")
