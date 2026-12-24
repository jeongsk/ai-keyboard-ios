#!/usr/bin/env python3
"""다음 단어 시험 글 만들기: python3 tools/split_next.py <자료 폴더> <출력 폴더>
한 줄이 이어지는 글 하나(줄바꿈은 \\n으로 적음). 파일마다 약 2만 낱말까지 같은 간격으로 뽑는다. 저장소에 넣지 않는다."""
import os
import sys

from corpus_next import documents

data, out = sys.argv[1], sys.argv[2]
LIMIT = 20000
for language, names in (("ko", ("tatoeba_ko", "chatbot", "nsmc", "wos", "mrc")), ("en", ("tatoeba_en", "oasst", "taskmaster"))):
    for name in names:
        for wanted in ("tune", "eval"):
            docs = [" ".join(d.replace("\\", " ").replace("\r", "").replace("\n", "\\n").split(" ")) for d in documents(data, name, wanted)]
            total = sum(len(d.replace("\\n", " ").split()) for d in docs)
            docs = docs[:: max(1, round(total / LIMIT))]
            with open(os.path.join(out, f"next_{wanted}_{name}.txt"), "w", encoding="utf-8") as f:
                f.write("\n".join(docs) + "\n")
            print(wanted, language, name, len(docs), "docs", sum(len(d.replace("\\n", " ").split()) for d in docs), "tokens")
