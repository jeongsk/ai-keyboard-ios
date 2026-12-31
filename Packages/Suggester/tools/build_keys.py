#!/usr/bin/env python3
"""키 경계 보정 표(ko_keys.bin, en_keys.bin)를 ko.bin, en.bin의 낱말 확률로 만든다.

앞 네 키(모자라면 낱말 시작 표시 ^)를 보고 다음 키의 확률을 낸다. 낮은 차수부터 섞는다.
    p = 1/27
    for n in 0...4: 앞 n키가 표에 있으면 p = (c(문맥, 키) + k·p) / (c(문맥) + k),  k = (문맥 뒤 서로 다른 키 수) × 2e-6
낱말 끝 표시($)도 셈에 넣는다. 확률은 1바이트 로그 값으로 줄인다.

형식(little endian): "KODD", 문맥 수 u32, 문맥 번호 u32 × 수(오름차순), 시작 위치 u32 × (수 + 1), 기록.
문맥 번호는 ^=27, a=1...z=26을 28진수로 이은 값(빈 문맥은 0).
기록: 표에 없는 키에 곱할 값 u8, 이어서 (키 0...25 u8, 확률 u8)을 본 키만. 빈 문맥은 26개를 모두 적는다.
u8 값 v는 exp(-v × 16.5 / 255)이다. 크기가 LIMIT를 넘지 않게 무게가 큰 문맥만 남긴다.
"""
import collections
import math
import os
import re
import struct

DATA = os.path.join(os.path.dirname(__file__), "..", "Sources")
N = 4
SCALE = 16.5 / 255
LIMIT = 1_000_000


def words(path):
    with open(path, "rb") as f:
        d = f.read()
    for i in range(struct.unpack_from("<I", d)[0]):
        a = struct.unpack_from("<I", d, 4 + 4 * i)[0]
        key = d[a + 1:a + 1 + d[a]].decode()
        value = struct.unpack_from("<H", d, a + 1 + d[a] + 1)[0]
        yield key, math.exp(value / 2000 - 25)


def code(context):
    number = 0
    for ch in context:
        number = number * 28 + (27 if ch == "^" else ord(ch) - 96)
    return number


def quantize(p):
    return min(255, max(0, round(-math.log(p) / SCALE)))


def build(lang):
    counts = [collections.defaultdict(lambda: collections.defaultdict(float)) for _ in range(N + 1)]
    for key, p in words(os.path.join(DATA, "Suggester", "Data", lang + ".bin")):
        key = key.lower()
        if not re.fullmatch("[a-z]+", key):
            continue
        s = "^" * N + key + "$"
        for i in range(N, len(s)):
            for n in range(N + 1):
                counts[n][s[i - n:i]][s[i]] += p

    letters = "abcdefghijklmnopqrstuvwxyz"
    distributions = {}  # 문맥 → (무게, 표에 없는 키에 곱할 값, {키: 확률})
    full = {}
    for n in range(N + 1):
        for context, seen in sorted(counts[n].items()):
            total = sum(seen.values())
            k = len(seen) * 2e-6
            lower = full[context[1:]] if n else {ch: 1 / 27 for ch in letters}
            probabilities = {ch: (seen.get(ch, 0) + k * lower[ch]) / (total + k) for ch in letters}
            full[context] = probabilities
            listed = letters if n == 0 else [ch for ch in letters if ch in seen]
            distributions[context] = (total, k / (total + k), {ch: max(probabilities[ch], 1e-7) for ch in listed})

    # 짧은 문맥은 긴 문맥보다 무게가 작을 수 없어, 무게 순으로 자르면 남은 문맥의 짧은 문맥도 남는다.
    order = sorted(distributions, key=lambda c: (-distributions[c][0], len(c), c))
    size, kept = 4 + 4 + 4, []
    for context in order:
        cost = 4 + 4 + 1 + 2 * len(distributions[context][2])
        if size + cost > LIMIT:
            break
        size += cost
        kept.append(context)

    kept.sort(key=code)
    records, offsets = bytearray(), []
    for context in kept:
        _, backoff, listed = distributions[context]
        offsets.append(len(records))
        records.append(quantize(backoff))
        for ch in sorted(listed):
            records += bytes((ord(ch) - 97, quantize(listed[ch])))
    offsets.append(len(records))
    out = bytearray(b"KODD")
    out += struct.pack("<I", len(kept))
    out += struct.pack(f"<{len(kept)}I", *(code(c) for c in kept))
    out += struct.pack(f"<{len(offsets)}I", *offsets)
    out += records
    path = os.path.join(DATA, "KeyOdds", "Data", lang + "_keys.bin")
    with open(path, "wb") as f:
        f.write(out)
    print(f"{lang}: 문맥 {len(kept)}/{len(distributions)}개, {len(out)}바이트")


for lang in ("ko", "en"):
    build(lang)
