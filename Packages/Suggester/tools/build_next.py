#!/usr/bin/env python3
"""다음 단어 표 만들기: python3 tools/build_next.py <자료 폴더> Sources/Suggester/Data
낱말 번호는 이미 있는 ko.bin·en.bin의 순서다. build_tables.py로 그 표를 다시 만들었으면 이것도 다시 돌린다.
비속어와 예문 인물 이름은 그 표에 없으므로 여기에도 나오지 않는다. 파일 형식은 Sources/Suggester/NextTable.swift 참고.
"""
import collections
import math
import os
import re
import struct
import sys

from corpus import ENGLISH, HANGUL, tokens
from corpus_next import documents

START = 0xFFFFFF  # 앞의 앞이 없음(문장 처음)
UNIGRAM, SUFFIX, WORD, PAIR, OPENING = 1, 2, 3, 4, 5
SPLIT = re.compile(r"(?<=[.?!…])\s+|\n+")
CHO = "r R s e E f a q Q t T d w W c z x v g".split()
JUNG = "k o i O j p u P h hk ho hl y n nj np nl b m ml l".split()
JONG = [""] + "r R rt s sw sg e f fr fa fq ft fx fv fg a q qt t T d w c z x v g".split()

# (자료, 가중치): 가중치와 아래 값은 tune 글로 골랐다.
SOURCES = {
    "ko": [("tatoeba_ko", 5), ("chatbot", 5), ("nsmc", 1), ("sts", 1), ("nli", 1), ("mnli", 0.5)],
    "en": [("tatoeba_en", 1), ("oasst", 2)],
}
SETTINGS = {
    "ko": dict(discount=1.0, word_least=2, pair_least=2, word_keep=4, pair_keep=3),
    "en": dict(discount=1.0, word_least=3, pair_least=4, word_keep=4, pair_keep=3),
}


def keys(word):
    result = ""
    for ch in word:
        v = ord(ch) - 0xAC00
        result += CHO[v // 588] + JUNG[v // 28 % 21] + JONG[v % 28]
    return result


def vocabulary(path, language):
    """{낱말: 번호}"""
    raw = open(path, "rb").read()
    count, = struct.unpack_from("<I", raw)
    index = {}
    for i, at in enumerate(struct.unpack_from(f"<{count}I", raw, 4)):
        index[raw[at + 1:at + 1 + raw[at]].decode()] = i
    return index


def suffix_key(text):
    """끝 한두 글자(BMP)."""
    value = 0
    for ch in text:
        value = value << 16 | ord(ch)
    return SUFFIX << 60 | value


class Counts:
    def __init__(self, data, language, index, sources):
        self.unigram = collections.Counter()
        self.contexts = collections.defaultdict(collections.Counter)  # 키 → {낱말 번호: 가중 횟수}
        self.openings = []  # 자료마다 따로
        korean = language == "ko"
        pattern = HANGUL if korean else ENGLISH
        number = {}

        def lookup(word):
            if word not in number:
                number[word] = index.get(keys(word) if korean else word.lower())
            return number[word]

        contexts, unigram = self.contexts, self.unigram
        for name, weight in sources:
            opening = collections.Counter()
            for document in documents(data, name, "train"):
                for sentence in SPLIT.split(document):
                    before = START
                    last = last_word = None
                    first = True
                    for token in tokens(sentence):
                        if not pattern.fullmatch(token):
                            before, last, last_word, first = None, None, None, False
                            continue
                        word = lookup(token)
                        if word is not None:
                            unigram[word] += weight
                            if first:
                                opening[word] += 1
                            if last_word is not None:
                                if korean:
                                    contexts[suffix_key(last_word[-1:])][word] += weight
                                    if len(last_word) > 1:
                                        contexts[suffix_key(last_word[-2:])][word] += weight
                                if last is not None:
                                    contexts[WORD << 60 | last][word] += weight
                                    if before is not None:
                                        contexts[PAIR << 60 | before << 24 | last][word] += weight
                        before = last if last_word is not None else START if first else None
                        last, last_word, first = word, token, False
            self.openings.append(opening)


def quantized(p):
    """확률을 u8로: p = exp(-q/16)."""
    return min(255, max(0, round(-16 * math.log(p)))) if p > 0 else 255


def table(counts, index, language, settings):
    """[(키, 남길 몫, [(번호, 확률)])]. 확률은 짧은 문맥과 이미 섞은 값이다."""
    discount = settings["discount"]
    total = sum(counts.unigram.values())
    sums = {}

    def weight(key):
        if key not in sums:
            c = counts.contexts.get(key)
            if c is None:
                sums[key] = (0, 1.0)
            else:
                t = sum(c.values())
                sums[key] = (t, discount * len(c) / (t + discount * len(c)))
        return sums[key]

    names = {i: w for w, i in index.items()} if language == "ko" else {}
    suffixes = suffixes_of(names) if language == "ko" else (lambda word: [])

    def chain(key):
        kind = key >> 60
        if kind == SUFFIX:
            text = key & 0xFFFFFFFF
            return [SUFFIX << 60 | (text & 0xFFFF)] if text >> 16 else []
        word = key & 0xFFFFFF
        below = suffixes(word)
        return below + [WORD << 60 | word] if kind == PAIR else below

    def probability(levels, word):
        p = counts.unigram[word] / total
        for key in levels:
            t, rest = weight(key)
            if t:
                p = counts.contexts[key].get(word, 0) / t * (1 - rest) + rest * p
        return p

    rows = []
    best = [(w, c / total) for w, c in counts.unigram.most_common(16)]
    rows.append((UNIGRAM << 60, 0.0, best))
    opening = collections.Counter()
    for c in counts.openings:
        t = sum(c.values())
        for word, n in c.items():
            opening[word] += n / t / len(counts.openings)
    if language == "en":  # 한국어 첫 낱말은 Tatoeba 밖에서 거의 맞지 않아 권하지 않는다.
        rows.append((OPENING << 60, 0.0, opening.most_common(12)))
    for key, c in counts.contexts.items():
        kind = key >> 60
        least, keep = {SUFFIX: (5, 12), WORD: (settings["word_least"], settings["word_keep"]),
                       PAIR: (settings["pair_least"], settings["pair_keep"])}[kind]
        shown = [(w, n) for w, n in c.items() if n >= least]
        if not shown:
            continue
        levels = chain(key) + [key]
        shown = sorted(((w, probability(levels, w)) for w, _ in shown), key=lambda x: (-x[1], x[0]))[:keep]
        rows.append((key, weight(key)[1], shown))
    return sorted(rows)


def suffixes_of(names):
    lead = {k: i for i, k in enumerate(CHO)}
    vowel = {k: i for i, k in enumerate(JUNG)}
    tail = {k: i for i, k in enumerate(JONG)}

    def syllables(text):
        out, i = [], 0
        while i < len(text):
            c = lead[text[i]]
            i += 1
            v = text[i:i + 2] if text[i:i + 2] in vowel else text[i]
            i += len(v)
            t = ""
            for n in (2, 1):
                part, after = text[i:i + n], text[i + n:i + n + 1]
                if len(part) == n and part in tail and (after == "" or after not in vowel):
                    t = part
                    break
            i += len(t)
            out.append(chr(0xAC00 + (c * 21 + vowel[v]) * 28 + tail[t]))
        return "".join(out)

    def suffixes(word):
        text = syllables(names[word])
        assert keys(text) == names[word]
        return [suffix_key(text[-1:])] + ([suffix_key(text[-2:])] if len(text) > 1 else [])

    return suffixes


def write(path, rows):
    """u32 문맥 수, u64 키들(정렬), u32 항목 시작 번호들(문맥 수 + 1), u32 항목들.
    항목은 낱말 번호 24비트 + 확률 8비트(위쪽). 문맥의 첫 항목은 남길 몫(0~255)이다."""
    items, starts = [], [0]
    for _, rest, shown in rows:
        items.append(round(rest * 255) << 24)
        items += [quantized(p) << 24 | word for word, p in shown]
        starts.append(len(items))
    with open(path, "wb") as f:
        f.write(struct.pack("<I", len(rows)))
        f.write(struct.pack(f"<{len(rows)}Q", *(key for key, _, _ in rows)))
        f.write(struct.pack(f"<{len(starts)}I", *starts))
        f.write(struct.pack(f"<{len(items)}I", *items))


if __name__ == "__main__":
    data, out = sys.argv[1:3]
    for language in sys.argv[3:] or ("ko", "en"):
        index = vocabulary(os.path.join(out, f"{language}.bin"), language)
        rows = table(Counts(data, language, index, SOURCES[language]), index, language, SETTINGS[language])
        path = os.path.join(out, f"{language}_next.bin")
        write(path, rows)
        print(language, len(rows), "contexts", os.path.getsize(path), "bytes")
