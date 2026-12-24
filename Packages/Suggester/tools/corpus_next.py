"""다음 단어 표와 시험에 쓰는 자료 읽기. build_next.py와 split_next.py가 같이 쓴다.

자료 폴더: kor.tsv eng.tsv(Tatoeba) chatbot.csv(Chatbot_data) nsmc.txt klue_sts.json klue_nli.json
mnli_ko.tsv(KorNLI) oasst.jsonl.gz(OASST1). 시험에만 쓰는 것: wos_dev.json mrc_dev.json(KLUE) tm_self.json(Taskmaster-1).
"""
import csv
import gzip
import hashlib
import json
import os

from corpus import sentences


def part(key):
    n = int(hashlib.md5(key.encode()).hexdigest()[:8], 16) % 10
    return "eval" if n == 0 else "tune" if n == 1 else "train"


def unique(texts):
    seen = set()
    for text in texts:
        text = text.strip()
        if text and text not in seen:
            seen.add(text)
            yield text


def documents(data, name, wanted):
    """이어지는 글 하나가 문서 하나다. 문장·발화 사이는 줄바꿈."""
    path = lambda file: os.path.join(data, file)
    if name in ("tatoeba_ko", "tatoeba_en"):
        yield from sentences(path("kor.tsv" if name == "tatoeba_ko" else "eng.tsv"), wanted)
    elif name == "chatbot":  # 답이 같은 질문은 거의 같은 글이라 답으로 나눈다.
        with open(path("chatbot.csv"), encoding="utf-8") as f:
            for question, answer, _ in list(csv.reader(f))[1:]:
                if part(answer) == wanted:
                    yield question + "\n" + answer
    elif name == "nsmc":
        with open(path("nsmc.txt"), encoding="utf-8") as f:
            next(f)
            for text in unique(line.rstrip("\n").split("\t")[1] for line in f):
                if part(text) == wanted:
                    yield text
    elif name == "oasst":  # 사람이 쓴 질문만, 대화 나무 단위로 나눈다.
        with gzip.open(path("oasst.jsonl.gz"), "rt", encoding="utf-8") as f:
            for line in f:
                m = json.loads(line)
                if m["lang"] == "en" and m["role"] == "prompter" and part(m["message_tree_id"]) == wanted:
                    yield m["text"]
    elif name in ("sts", "nli", "mnli"):  # 표에만 쓴다.
        if wanted != "train":
            return
        if name == "mnli":
            with open(path("mnli_ko.tsv"), encoding="utf-8") as f:
                next(f)
                yield from unique(t for line in f for t in line.rstrip("\n").split("\t")[:2])
        else:
            with open(path(f"klue_{name}.json"), encoding="utf-8") as f:
                rows = json.load(f)
            fields = ("sentence1", "sentence2") if name == "sts" else ("premise", "hypothesis")
            # NSMC에서 온 문장은 NSMC 시험 문장과 겹칠 수 있어 뺀다.
            yield from unique(r[k] for r in rows if r.get("genre") != "NSMC" for k in fields)
    elif name in ("wos", "mrc", "taskmaster"):  # 시험에만 쓴다.
        if wanted == "train":
            return
        with open(path({"wos": "wos_dev.json", "mrc": "mrc_dev.json", "taskmaster": "tm_self.json"}[name]), encoding="utf-8") as f:
            rows = json.load(f)
        if name == "wos":
            texts = ("\n".join(turn["text"] for turn in r["dialogue"]) for r in rows)
        elif name == "mrc":
            texts = unique(p["context"] for r in rows["data"] for p in r["paragraphs"])
        else:
            texts = ("\n".join(u["text"] for u in r["utterances"]) for r in rows)
        for text in texts:
            if (int(hashlib.md5(text.encode()).hexdigest()[:8], 16) % 2 == 0) == (wanted == "eval"):
                yield text
