"""Tatoeba 문장 나누기와 낱말 자르기. build_tables.py와 eval 만들기가 같이 쓴다."""
import hashlib
import re


def part(sentence_id):
    """문장 ID 해시로 80% train, 10% tune, 10% eval."""
    n = int(hashlib.md5(sentence_id.encode()).hexdigest()[:8], 16) % 10
    return "eval" if n == 0 else "tune" if n == 1 else "train"


def sentences(path, wanted):
    with open(path, encoding="utf-8") as f:
        for line in f:
            fields = line.rstrip("\n").split("\t")
            if len(fields) == 3 and part(fields[0]) == wanted:
                yield fields[2]


def tokens(sentence):
    """키보드가 낱말로 넘기는 것: 공백으로 나누고 바깥 문장부호를 벗긴다. 안쪽 아포스트로피는 남긴다."""
    for raw in sentence.replace("’", "'").split():
        word = re.sub(r"^[^\w]+|[^\w]+$", "", raw)
        if word:
            yield word


HANGUL = re.compile("[가-힣]+")
ENGLISH = re.compile("[A-Za-z]+(?:'[A-Za-z]+)*")
