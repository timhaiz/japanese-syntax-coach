"""Rebuild the 202612160002 exercises and compare the app and four pinned legacy files.

Run from the project root with python3 scripts/apple-review/verify-content-origin.py
after archiving. Pass --archive PATH.xcarchive if the archive was moved.
"""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unicodedata
from collections import Counter

ROOT = Path(__file__).resolve().parents[2]
BUILD = "202612160002"
LEGACY_REVISION = "63c81f9968fcb6dce2c758647503a50621444b37"
COURSE = "builtin-japanese-syntax.json"
RESOURCES = ROOT / "ios/JapaneseSyntaxCoach/Resources"
DRAFT = ROOT / "content/beginner/drafts.tsv"
GENERATOR = ROOT / "scripts/textbook/build-scenes.py"
LEGACY_FILES = (
    f"ios/JapaneseSyntaxCoach/Resources/{COURSE}",
    "docs/textbooks/shin-standard-japanese-beginner-lower.json",
    "docs/textbooks/shin-standard-japanese-intermediate-upper.json",
    "docs/textbooks/shin-standard-japanese-intermediate-lower.json",
)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def normalize(text):
    return "".join(c for c in unicodedata.normalize("NFKC", text)
                   if not c.isspace() and not unicodedata.category(c).startswith("P"))


def strings(value):
    if isinstance(value, str):
        yield normalize(value)
    elif isinstance(value, (dict, list)):
        for item in value.values() if isinstance(value, dict) else value:
            yield from strings(item)


def compare_legacy(course):
    fields = []
    records = {}
    for path in LEGACY_FILES:
        data = subprocess.check_output(["git", "show", f"{LEGACY_REVISION}:{path}"], cwd=ROOT)
        fields.extend(strings(json.loads(data)))
        records[path] = hashlib.sha256(data).hexdigest()
    unique = set(fields)
    examples = [normalize(card["example"]) for lesson in course["lessons"] for card in lesson["grammar"]]
    # Compare whole fields in either direction, not arbitrary shared n-grams.
    long_fields = [value for value in unique if len(value) >= 8]
    contained = sum(len(s) >= 8 and any(s in old or old in s for old in long_fields) for s in examples)
    return {
        "revision": LEGACY_REVISION,
        "filesSHA256": records,
        "stringFields": len(fields),
        "normalization": "NFKC, remove whitespace and Unicode punctuation",
        "exactExampleMatches": sum(s in unique for s in examples),
        "examplesContainingOrContainedInWholeLegacyFieldBothAtLeast8Chars": contained,
        "exactScenarioTitleMatches": sum(normalize(x["title"]) in unique for x in course["lessons"]),
        "exactPromptMatches": sum(normalize(x["prompt"]) in unique for x in course["questions"]),
        "exactHintMatches": sum(normalize(x["hint"]) in unique for x in course["questions"]),
    }


def verify(archive):
    app = archive / "Products/Applications/JapaneseSyntaxCoach.app"
    info = plistlib.loads((app / "Info.plist").read_bytes())
    require((info["CFBundleIdentifier"], info["CFBundleVersion"]) == ("com.juxintong.nihongo", BUILD),
            "Unexpected app or build")
    with DRAFT.open(encoding="utf-8") as f:
        rows = list(csv.DictReader(f, delimiter="\t"))
    require(len(rows) == 48, "Unexpected draft size")
    with tempfile.TemporaryDirectory(prefix="scene-check-") as tmp:
        out = Path(tmp)
        subprocess.run([sys.executable, str(GENERATOR), tmp, "1"], cwd=ROOT, check=True,
                       stdout=sys.stderr)
        package = out / "releases/1/course.json"
        course = json.loads(package.read_bytes())["textbook"]
        hashes = json.loads((out / "manifest.json").read_bytes())["audio"]
        types = Counter(q["type"] for q in course["questions"])
        require(len(course["lessons"]) == 24 and types == {"助词": 48, "翻译": 48, "选择": 24},
                "Unexpected lesson or exercise counts")
        examples = [card["example"] for lesson in course["lessons"] for card in lesson["grammar"]]
        require(len(examples) == len(set(examples)) == len(set(hashes.values())) == 48
                and set(examples) == set(hashes), "Expected one distinct MP3 per example")
        manifest = {text: digest + ".mp3" for text, digest in hashes.items()}
        for folder in (RESOURCES, app):
            require((folder / COURSE).read_bytes() == package.read_bytes(), f"Course mismatch in {folder}")
            audio = folder / "JapaneseAudio"
            require(json.loads((audio / "manifest.json").read_bytes())["sentences"] == manifest,
                    f"Audio mapping mismatch in {folder}")
            require({p.name for p in folder.rglob("*.mp3")} == set(manifest.values())
                    and len(list(folder.rglob("*.mp3"))) == 48, f"MP3 inventory mismatch in {folder}")
            for name in manifest.values():
                require(sha256(audio / name) == sha256(out / "audio" / name) == name[:-4],
                        f"MP3 SHA-256 mismatch for {name}")
        credits = app / "JapaneseAudio/Voice-Credits.txt"
        require(credits.read_bytes() == (RESOURCES / "JapaneseAudio/Voice-Credits.txt").read_bytes()
                and "Creative Commons Attribution 3.0" in credits.read_text(), "Voice credits mismatch")
        comparison = compare_legacy(course)
        return {
            "build": BUILD,
            "bundle": info["CFBundleIdentifier"],
            "draftRows": len(rows),
            "draftCredits": sorted({row["执笔"] for row in rows}),
            "draftDates": sorted({row["日期"] for row in rows}),
            "draftSHA256": sha256(DRAFT),
            "generatorSHA256": sha256(GENERATOR),
            "courseSHA256": sha256(package),
            "voiceCreditsSHA256": sha256(credits),
            "byteIdenticalToRebuildInResourcesAndArchive": {
                "lessons": len(course["lessons"]), "examples": len(examples),
                "questions": len(course["questions"]), "types": types, "mp3Files": len(hashes),
            },
            "legacyComparison": comparison,
            "audioSHA256ByExample": hashes,
        }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path,
                        default=ROOT / f"build/apple-review/JapaneseSyntaxCoach-{BUILD}.xcarchive")
    result = verify(parser.parse_args().archive)
    print(json.dumps(result, ensure_ascii=False, indent=2))
    check = result["legacyComparison"]
    if check["exactExampleMatches"] or check["examplesContainingOrContainedInWholeLegacyFieldBothAtLeast8Chars"]:
        sys.exit("Legacy sentence comparison differs from the report.")
