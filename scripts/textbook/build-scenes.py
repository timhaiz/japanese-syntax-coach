"""Build a Storage release from the dated exercise manuscripts."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
RESOURCES = ROOT / "ios/JapaneseSyntaxCoach/Resources"
parser = argparse.ArgumentParser()
parser.add_argument("output", type=Path)
parser.add_argument("version", type=int)
parser.add_argument("--drafts", type=Path, default=ROOT / "content/beginner/drafts.tsv")
parser.add_argument("--bundle", action="store_true", help="also replace the offline app resources")
args = parser.parse_args()
if args.version < 1:
    parser.error("version must be positive")
out = args.output
audio = out / "audio"
audio.mkdir(parents=True, exist_ok=True)
release = out / "releases" / str(args.version)
release.mkdir(parents=True, exist_ok=True)
prefix = Path(subprocess.check_output(["brew", "--prefix", "open-jtalk"], text=True).strip())
voice = prefix / "voice/m100/nitech_jp_atr503_m001.htsvoice"
lessons, questions, clips, ids = {}, [], {}, set()

def encode(obj):
    return json.dumps(obj, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode()

def digest(data):
    return hashlib.sha256(data).hexdigest()

def options(words, offset):
    items = words[offset:] + words[:offset]
    return [f"{key}：{word}" for key, word in zip("ABC", items)]

with args.drafts.open() as manuscript, tempfile.TemporaryDirectory() as temp:
    for row in csv.DictReader(manuscript, delimiter="\t"):
        lesson = int(row["课程ID"])
        card = row["例句ID"]
        qid = f"S{lesson}-{card}"
        if lesson < 101 or not re.fullmatch(r"[0-9]{2}", card) or qid in ids or not all(row.values()):
            raise ValueError(f"Invalid manuscript row {qid}")
        ids.add(qid)
        marked = row["例句（方括号为练习空格）"]
        particle, = re.findall(r"\[([^\]]+)\]", marked)
        sentence = marked.replace("[" + particle + "]", particle)
        gloss = row["中文情境译文"]
        hint = row["接续与讲解"]
        item = lessons.setdefault(lesson, dict(id=lesson, title=row["主题"], goal=row["目标"], grammar=[]))
        item["grammar"].append(dict(pattern=row["句型"], meaning=gloss, example=sentence, connection=row["句型"], explanation=hint))
        candidates = [particle, *row["备选助词"].split("/")]
        if len(set(candidates)) != 3 or len(candidates) != 3:
            raise ValueError(f"Invalid options {qid}")
        base = dict(lessonId=lesson, hint=hint)
        questions.append(dict(base, id=qid+"-P", type="助词", prompt=marked.replace("["+particle+"]", "___")+"（"+gloss+"）",
                              answer=particle, options=options(candidates, (lesson+int(card))%3)))
        questions.append(dict(base, id=qid+"-T", type="翻译", prompt=gloss, answer=sentence))
        wav = Path(temp) / "voice.wav"
        mp3 = Path(temp) / "voice.mp3"
        subprocess.run([str(prefix/"bin/open_jtalk"), "-x", str(prefix/"dic"), "-m", str(voice),
                        "-r", "0.92", "-ow", str(wav)], input=sentence+"\n", text=True, check=True)
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", str(wav), "-map_metadata", "-1",
                        "-codec:a", "libmp3lame", "-b:a", "64k", str(mp3)], check=True)
        data = mp3.read_bytes()
        sha = digest(data)
        (audio / (sha+".mp3")).write_bytes(data)
        clips[sentence] = sha

for lesson, item in lessons.items():
    if len(item["grammar"]) < 2 or len(item["grammar"])*2+1 > 20:
        raise ValueError(f"Each lesson needs 2–9 examples: {lesson}")
    first, second = item["grammar"][:2]
    words = [first["example"], second["example"]]
    if first["example"] == second["example"]:
        raise ValueError(f"Identical choices {lesson}")
    if lesson % 2:
        words.reverse()
    questions.append(dict(id=f"S{lesson}-C", lessonId=lesson, type="选择",
                          prompt="请选择能表达「"+first["meaning"]+"」的日语句子。",
                          options=[f"{key}：{word}" for key,word in zip("AB",words)],
                          answer="AB"[words.index(first["example"])], hint=first["explanation"]))

course = dict(id="builtin-japanese-syntax", title="初级日语语法练习", shortTitle="情境练习",
              description="从社区生活中的小事练习日语表达，听句子、选助词，再试着自己说。", lessons=list(lessons.values()), questions=questions)
package = encode(dict(schemaVersion=1, contentHash=digest(encode(course)), textbook=course))
(release/"course.json").write_bytes(package)
(out/"manifest.json").write_bytes(encode(dict(schemaVersion=1, version=args.version, courseSHA256=digest(package), audio=clips)))
if args.bundle:
    target = RESOURCES/"JapaneseAudio"
    target.mkdir(exist_ok=True)
    for old in target.glob("*.mp3"):
        old.unlink()
    for sha in set(clips.values()):
        (target/(sha+".mp3")).write_bytes((audio/(sha+".mp3")).read_bytes())
    (target/"manifest.json").write_bytes(encode(dict(sentences={s:h+".mp3" for s,h in clips.items()})))
    (target/"Voice-Credits.txt").write_text((prefix/"voice/m100/README").read_text().split("Installation")[0])
    (RESOURCES/"builtin-japanese-syntax.json").write_bytes(package)
print(f"Version {args.version}: {len(lessons)} lessons, {len(questions)} questions, {len(clips)} recordings.")
