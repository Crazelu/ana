#!/usr/bin/env python3
"""Builds Ana's offline dictionary from English-Dictionary-Open-Source v2.

    python3 tool/build_dictionary.py path/to/dictionary.jsonl.gz

Writes to assets/dictionary/:
  dictionary.db   entries, senses, related words and inflected forms
  lexicon.txt     every word the speech decoder may hear, sorted bytewise.
                  One per line; the last character is the word's class (below).

Standard library only.
"""
import collections
import gzip
import json
import os
import re
import sqlite3
import sys
import unicodedata

OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "dictionary")

# Word classes, used as a prior by lib/speech/lexicon.dart. Keep in sync.
IN_BOTH, MODERN, WEBSTER, INFLECTED, PHRASE, NAME = range(6)

SPEAKABLE = re.compile(r"[a-z][a-z']*( [a-z][a-z']*)*")
AS_IN = re.compile(r"[;,:]?\s*as,\s+(.+)$")
MAX_RELATED = 8


def key_of(word):
    """The spoken form of a headword: lowercase, no accents, no hyphens."""
    word = word.replace("æ", "ae").replace("œ", "oe").replace("’", "'")
    word = unicodedata.normalize("NFKD", word)
    word = "".join(c for c in word if not unicodedata.combining(c)).lower()
    return " ".join(word.replace("-", " ").replace(".", "").split())


SOUNDS = [(re.compile(a), b) for a, b in [
    ("^wr", "r"), ("^(kn|gn|pn|mn)", "n"), ("^ps", "s"), ("^wh", "w"),
    ("ph", "f"), ("ique$", "Ek"), ("que$", "k"), ("qu", "kw"), ("ck", "k"),
    ("mb$", "m"), ("eigh", "A"), ("igh", "I"), ("gh", ""),
    ("^([^aeiouy]+)(ye|y|ie|ey)$", r"\1I"),
    ("(ier|eer|ere)$", "Er"), ("(oar|ore|oor)$", "Or"), ("(air|are)$", "Ar"),
    ("a([^aeiouy])e$", r"A\1"), ("e([^aeiouy])e$", r"E\1"),
    ("i([^aeiouy])e$", r"I\1"), ("o([^aeiouy])e$", r"O\1"),
    ("u([^aeiouy])e$", r"U\1"),
    ("ai|ay|ei|ey", "A"), ("ee|ea|ie", "E"), ("oa|ow$|oe$", "O"),
    ("oux|oo|ue|ew|ui", "U"), ("au|aw", "W"),
    ("c(?=[eiyEI])", "s"), ("c(?!h)", "k"), (r"([^aeiou])\1", r"\1"),
    ("(?<=.)e$", ""),
]]


def sound_of(key):
    """A rough phonetic spelling: words sharing one are likely homophones."""
    for pattern, sound in SOUNDS:
        key = pattern.sub(sound, key)
    return key


def inflections(word, pos):
    if not (word.isalpha() and word.islower() and len(word) > 2):
        return
    ends_cy = word[-1] == "y" and word[-2] not in "aeiou"
    hisses = word.endswith(("s", "x", "z", "ch", "sh"))
    if pos in ("noun", "verb"):
        yield word[:-1] + "ies" if ends_cy else word + ("es" if hisses else "s")
    if pos == "verb":
        vowels = len(re.findall("[aeiouy]+", word))
        stem = word
        if vowels == 1 and re.search("[^aeiou][aeiou][^aeiouwxy]$", word):
            stem = word + word[-1]
        yield word + "d" if word[-1] == "e" else (
            word[:-1] + "ied" if ends_cy else stem + "ed")
        yield word[:-1] + "ing" if re.search("[^eoy]e$", word) else stem + "ing"
    if pos == "adjective" and len(word) > 3:
        if word.endswith("ic"):
            yield word + "ally"
        elif word.endswith("le") and word[-3] not in "aeiou":
            yield word[:-1] + "y"
        else:
            yield word[:-1] + "ily" if ends_cy else word + "ly"


def main(source):
    with gzip.open(source, "rt", encoding="utf-8") as f:
        rows = [json.loads(line) for line in f]

    entries = {}  # key -> {"word", "senses", "sources", "lower"}
    forms = {}  # inflected key -> base key
    members = collections.defaultdict(list)  # synset -> headwords

    for r in rows:
        key = key_of(r["word"])
        if not key:
            continue
        if r["base_word"]:
            forms.setdefault(key, key_of(r["base_word"]))
            continue
        # Definitions are read aloud exactly as shown.
        definition = re.sub(r"\besp\.", "especially", r["definition"].strip())
        if r["source"] == "webster1913" and re.fullmatch(
                r"of [A-Z][\w-]+\.?", definition):
            continue
        pos = r["pos"]
        example = next((e for e in r["examples"]
                        if key.split()[0][:5] in key_of(e)), None)
        if r["source"] == "webster1913":
            if definition.startswith("To ") and pos != "verb":
                pos = "verb"  # v2 files many of Webster's verb senses elsewhere
            m = AS_IN.search(definition)
            if m and m.start() > 8:
                usage = m.group(1).strip()
                if key[:5] in key_of(usage):
                    example = example or usage
                definition = definition[:m.start()].rstrip(" ;,:") + "."
        e = entries.setdefault(
            key, {"word": r["word"], "senses": [], "sources": set(),
                  "lower": False})
        if r["word"].islower() and not e["lower"]:
            e["word"], e["lower"] = r["word"], True
        e["sources"].add(r["source"])
        e["senses"].append((not r["word"].islower(),
                            r["source"] != "oewn", len(e["senses"]), pos,
                            definition, example, r["synset_id"]))
        if r["synset_id"]:
            members[r["synset_id"]].append(r["word"])

    for e in entries.values():
        # Modern senses first, each source in its own order (commonest first).
        # Capitalised ones go last: "set" is rarely the Egyptian god.
        e["senses"].sort(key=lambda s: s[:3])
        e["senses"] = [s[3:] for s in e["senses"]]

    # Near-synonyms from one-word glosses: "...; skeptical; unbelieving."
    poses = {k: {s[0] for s in e["senses"]} for k, e in entries.items()}
    glosses = collections.defaultdict(list)
    for key, e in entries.items():
        for n, (pos, definition, *_) in enumerate(e["senses"]):
            for part in re.split("[;,]", definition):
                m = re.fullmatch(r"([\w-]+)(?: or ([\w-]+))?", part.strip(" ."))
                for g in map(key_of, filter(None, m.groups() if m else ())):
                    if (g != key and g.isalpha() and len(g) > 2
                            and g in entries and pos and pos in poses[g]):
                        glosses[key].append((g, n))
    reverse = collections.defaultdict(list)
    for key, gs in glosses.items():
        for g, _ in gs:
            if IN_BOTH_SOURCES <= entries[key]["sources"]:
                reverse[g].append(key)

    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, "dictionary.db")
    if os.path.exists(path):
        os.remove(path)
    db = sqlite3.connect(path)
    db.executescript("""
        PRAGMA page_size = 4096;
        CREATE TABLE entries(id INTEGER PRIMARY KEY, key TEXT, word TEXT,
                             sound TEXT); -- null if unlikely to be asked for
        CREATE TABLE senses(entry_id INT, rank INT, pos TEXT, definition TEXT,
                            example TEXT, PRIMARY KEY(entry_id, rank))
                            WITHOUT ROWID;
        CREATE TABLE related(entry_id INT, rank INT, word TEXT, exact INT,
                             sense INT, -- rank of the sense it goes with
                             PRIMARY KEY(entry_id, rank)) WITHOUT ROWID;
        CREATE TABLE forms(form TEXT PRIMARY KEY, base TEXT) WITHOUT ROWID;
    """)
    for i, (key, e) in enumerate(sorted(entries.items()), 1):
        common = key.isalpha() and e["lower"] and "oewn" in e["sources"]
        db.execute("INSERT INTO entries VALUES(?,?,?,?)", (
            i, key, e["word"], sound_of(key) if common else None))
        db.executemany("INSERT INTO senses VALUES(?,?,?,?,?)", [
            (i, n, *s[:3]) for n, s in enumerate(e["senses"])])
        related = {}
        for n, s in enumerate(e["senses"]):
            for w in members.get(s[3], ()):
                related.setdefault(key_of(w), (w, 1, n))
        exact = len(related)
        for g, n in glosses[key] + [(g, None) for g in sorted(reverse[key])]:
            related.setdefault(g, (entries[g]["word"], 0, n))
        related.pop(key, None)
        db.executemany("INSERT INTO related VALUES(?,?,?,?,?)", [
            (i, n, *r) for n, r in
            enumerate(list(related.values())[:max(exact, MAX_RELATED)])])

    lexicon = {}
    for key, e in entries.items():
        if not SPEAKABLE.fullmatch(key) or e["word"].startswith("-"):
            continue
        if len(key) < 2 or (e["word"].isupper() and len(key) < 6):
            continue
        both = IN_BOTH_SOURCES <= e["sources"]
        if len(key) == 2 and not both:
            continue
        lexicon[key] = (NAME if not e["lower"] else PHRASE if " " in key
                        else IN_BOTH if both
                        else MODERN if "oewn" in e["sources"] else WEBSTER)

    forms = {f: b for f, b in forms.items() if b in entries}
    for key, e in entries.items():
        if "oewn" in e["sources"] and e["lower"]:
            for pos in dict.fromkeys(s[0] for s in e["senses"] if s[3]):
                for form in inflections(key, pos):
                    if form not in entries:
                        forms.setdefault(form, key)
    db.executemany("INSERT INTO forms VALUES(?,?)", sorted(forms.items()))
    for form in forms:
        if SPEAKABLE.fullmatch(form) and len(form) > 2:
            lexicon.setdefault(form, INFLECTED)

    db.execute("CREATE INDEX entries_key ON entries(key)")
    db.execute("CREATE INDEX entries_sound ON entries(sound)")
    db.commit()
    db.execute("VACUUM")
    db.close()
    with open(os.path.join(OUT, "lexicon.txt"), "w", encoding="ascii",
              newline="\n") as f:
        for key in sorted(lexicon):
            f.write(f"{key}{lexicon[key]}\n")
    print(f"{len(entries)} entries, {len(forms)} forms, "
          f"{len(lexicon)} speakable, "
          f"{os.path.getsize(path) / 1e6:.1f} MB database")


IN_BOTH_SOURCES = {"oewn", "webster1913"}

if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
