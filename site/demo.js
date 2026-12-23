"use strict";
(() => {
  // 두벌식 조합. 받침이 될 수 있는지와 겹모음, 겹받침만 표로 둔다.
  const CHO = [..."ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ"];
  const JUNG = [..."ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ"];
  const JONG = ["", ..."ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ"];
  const JAMO = {};
  [..."qwertyuiopasdfghjklzxcvbnm"].forEach((k, i) => { JAMO[k] = [..."ㅂㅈㄷㄱㅅㅛㅕㅑㅐㅔㅁㄴㅇㄹㅎㅗㅓㅏㅣㅋㅌㅊㅍㅠㅜㅡ"][i]; });
  const SHIFTED = { Q: "ㅃ", W: "ㅉ", E: "ㄸ", R: "ㄲ", T: "ㅆ", O: "ㅒ", P: "ㅖ" };
  const DOUBLE = {
    ㅗㅏ: "ㅘ", ㅗㅐ: "ㅙ", ㅗㅣ: "ㅚ", ㅜㅓ: "ㅝ", ㅜㅔ: "ㅞ", ㅜㅣ: "ㅟ", ㅡㅣ: "ㅢ",
    ㄱㅅ: "ㄳ", ㄴㅈ: "ㄵ", ㄴㅎ: "ㄶ", ㄹㄱ: "ㄺ", ㄹㅁ: "ㄻ", ㄹㅂ: "ㄼ", ㄹㅅ: "ㄽ", ㄹㅌ: "ㄾ", ㄹㅍ: "ㄿ", ㄹㅎ: "ㅀ", ㅂㅅ: "ㅄ",
  };
  const PARTS = Object.fromEntries(Object.entries(DOUBLE).map(([pair, one]) => [one, [...pair]]));
  const jamo = (key) => SHIFTED[key] || JAMO[key.toLowerCase()] || key;

  function compose(keys) {
    let out = "", cho = "", jung = "", jong = "";
    const flush = () => {
      out += cho && jung
        ? String.fromCharCode(0xAC00 + (CHO.indexOf(cho) * 21 + JUNG.indexOf(jung)) * 28 + JONG.indexOf(jong))
        : cho + jung;
      cho = jung = jong = "";
    };
    for (const key of keys) {
      const j = jamo(key);
      if (JUNG.includes(j)) {
        if (jong) {
          // 받침(겹받침이면 뒤쪽)이 다음 글자의 첫소리로 넘어간다.
          const [stay, move] = PARTS[jong] || ["", jong];
          jong = stay;
          flush();
          cho = move; jung = j;
        } else if (jung && DOUBLE[jung + j]) jung = DOUBLE[jung + j];
        else { if (jung) flush(); jung = j; }
      } else if (CHO.includes(j)) {
        if (cho && jung && !jong && JONG.includes(j)) jong = j;
        else if (jong && DOUBLE[jong + j]) jong = DOUBLE[jong + j];
        else { if (cho || jung) flush(); cho = j; }
      } else { flush(); out += j; }
    }
    flush();
    return out;
  }
  globalThis.__compose = compose;
  if (typeof document === "undefined") return;

  const KOREAN = ["dkssud", "gksrmf", "rkatkgkqslek", "zlqhem", "dhsmf"];   // 영문 자판에서 친 한국어
  const ENGLISH = ["hello", "meeting", "keyboard", "test"];                 // 한글 자판에서 친 영어
  const $ = (id) => document.getElementById(id);
  const demo = $("demo"), screen = $("screen"), notice = $("notice"), board = $("keys"), examples = $("examples");

  // before + 바뀐 단어(mark) + after + 치는 중인 단어(keys)
  let before = "", mark = "", after = "", keys = "";
  let korean = false, shift = false, pop = false;
  let last = null;            // 방금 바꾼 것 { typed, keys }
  let run = 0;                // 자동 입력 번호. 바뀌면 앞의 자동 입력이 멈춘다.
  const exceptions = new Set();

  const typed = () => (korean ? compose(keys) : keys);
  const conversion = () => {
    const word = keys.toLowerCase();
    if (!keys || exceptions.has(word)) return null;
    if (!korean && KOREAN.includes(word)) return compose(word);
    if (korean && ENGLISH.includes(word)) return word;
    return null;
  };
  const say = (text) => { if (notice.textContent !== text) notice.textContent = text; };

  function press(key) {
    if (!last) say("");
    last = null;
    keys += shift ? key.toUpperCase() : key;
    shift = false;
    draw();
  }
  function space() {
    const result = conversion();
    if (result) {
      const original = typed();
      before += mark + after; mark = result; after = " ";
      last = { typed: original, word: keys.toLowerCase() };
      pop = true;
      say(result + " ← " + original);
    } else {
      after += typed() + " ";
      last = null;
      say("");
    }
    keys = "";
    draw();
  }
  function backspace() {
    if (last) {
      exceptions.add(last.word);
      before += last.typed + after; mark = ""; after = "";
      say(last.typed + "(으)로 되돌렸습니다");
      last = null;
    } else if (keys) keys = keys.slice(0, -1);
    else if (after) after = [...after].slice(0, -1).join("");
    else if (mark) mark = [...mark].slice(0, -1).join("");
    else before = [...before].slice(0, -1).join("");
    draw();
  }
  function setLayout(toKorean) {
    // 치던 단어는 그 자판의 글자로 굳힌다.
    after += typed(); keys = ""; last = null;
    korean = toKorean; shift = false;
    draw();
  }

  const button = (cls, label, action) => {
    const b = document.createElement("button");
    b.type = "button"; b.className = "key " + cls; b.textContent = label;
    b.addEventListener("click", () => { run++; action(); });
    return b;
  };
  const letters = {};
  const rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map((line) => {
    const row = document.createElement("div");
    row.className = "row";
    for (const k of line) row.append(letters[k] = button("", k, () => press(k)));
    return row;
  });
  const shiftKey = button("side", "⇧", () => { shift = !shift; draw(); });
  shiftKey.setAttribute("aria-label", "시프트");
  const deleteKey = button("side", "⌫", backspace);
  deleteKey.setAttribute("aria-label", "지우기");
  rows[2].prepend(shiftKey); rows[2].append(deleteKey);
  const langKey = button("lang", "한/영", () => setLayout(!korean));
  const spaceKey = button("space", "스페이스", space);
  const bottom = document.createElement("div");
  bottom.className = "row"; bottom.append(langKey, spaceKey);
  board.append(...rows, bottom);

  function draw() {
    screen.textContent = "";
    const caret = document.createElement("span");
    caret.className = "caret";
    screen.append(before);
    if (mark) {
      const m = document.createElement("mark");
      m.textContent = mark;
      if (pop) m.className = "pop";
      screen.append(m);
    }
    pop = false;
    screen.append(after + typed(), caret);
    for (const [k, b] of Object.entries(letters)) {
      const key = shift ? k.toUpperCase() : k;
      b.textContent = korean ? jamo(key) : key;
    }
    shiftKey.setAttribute("aria-pressed", shift);
    langKey.setAttribute("aria-label", "한/영 전환, 지금은 " + (korean ? "한글" : "영문") + " 자판");
    spaceKey.classList.toggle("next", conversion() !== null);
  }

  // 컴퓨터 키보드. 한글 입력기가 켜져 있어도 되도록 글자가 아니라 키 자리를 읽는다.
  demo.addEventListener("keydown", (e) => {
    if (e.ctrlKey || e.metaKey || e.altKey) return;
    const onButton = e.target.closest("button");
    if (onButton && (e.code === "Space" || e.code === "Enter")) return;
    if (examples.contains(e.target)) return;
    if (e.code.startsWith("Key")) {
      shift = e.shiftKey || shift;
      run++; press(e.code[3].toLowerCase());
    } else if (e.code === "Space") { run++; space(); }
    else if (e.code === "Backspace") { run++; backspace(); }
    else return;
    e.preventDefault();
  });

  const wait = (ms) => new Promise((done) => setTimeout(done, ms));
  const flash = (b) => { b.classList.add("down"); setTimeout(() => b.classList.remove("down"), 110); };
  async function play(word, toKorean) {
    const mine = ++run;
    exceptions.delete(word);
    before = mark = after = keys = ""; last = null; korean = toKorean; shift = false;
    say(""); draw();
    for (const k of word) {
      await wait(130);
      if (mine !== run) return;
      flash(letters[k]); press(k);
    }
    await wait(600);
    if (mine !== run) return;
    flash(spaceKey); space();
  }
  for (const [word, toKorean] of [["dkssud", false], ["rkatkgkqslek", false], ["hello", true], ["meeting", true]]) {
    const b = document.createElement("button");
    b.type = "button";
    b.textContent = toKorean ? compose(word) : word;
    b.setAttribute("aria-label", b.textContent + " 쳐 보기");
    b.addEventListener("click", () => play(word, toKorean));
    examples.append(b);
  }
  examples.hidden = false;

  keys = "dkssud";
  say("스페이스를 눌러 보세요");
  draw();
})();
