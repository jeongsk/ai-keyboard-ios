#!/usr/bin/env python3
"""조정용·평가용 문장 파일 만들기: python3 tools/split.py <자료 폴더> <출력 폴더>
출력은 문장당 한 줄(낱말을 공백으로). 영어는 파일 순서에서 같은 간격으로 뽑은 6,000문장만 쓴다. 저장소에 넣지 않는다."""
import os
import sys

from corpus import sentences, tokens

data, out = sys.argv[1], sys.argv[2]
for language, name, limit in (("ko", "kor.tsv", None), ("en", "eng.tsv", 6000)):
    for wanted in ("tune", "eval"):
        lines = [" ".join(tokens(s)) for s in sentences(os.path.join(data, name), wanted)]
        lines = [line for line in lines if line]
        if limit:
            lines = lines[:: max(1, len(lines) // limit)][:limit]
        with open(os.path.join(out, f"{wanted}_{language}.txt"), "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        print(wanted, language, len(lines), "sentences", sum(len(line.split()) for line in lines), "tokens")
