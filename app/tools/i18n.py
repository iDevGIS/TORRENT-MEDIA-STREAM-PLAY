"""
Build the UI translations.

    python tools/i18n.py          # lupdate -> fill from tools/translations.py -> lrelease
    python tools/i18n.py --check  # also fail if a source string has no translation

Strings come from qsTr() in p2pstream/qml/*.qml and QCoreApplication.translate() in
p2pstream/*.py. English is the source language; p2pstream_en.qm only adds plural forms.
"""
from __future__ import annotations

import glob
import os
import subprocess
import sys
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.dirname(HERE)
OUT = os.path.join(APP, "p2pstream", "i18n")
sys.path.insert(0, HERE)
from translations import EN_PLURALS, LANGS, T  # noqa: E402


def run(tool: str, *args: str) -> None:
    subprocess.run([tool, *args], check=True, cwd=APP, stdout=subprocess.DEVNULL)


def fill(ts_path: str, lang: str) -> list[str]:
    tree = ET.parse(ts_path)
    root = tree.getroot()
    missing = []
    col = LANGS.index(lang) if lang in LANGS else -1
    for msg in root.iter("message"):
        src = msg.find("source").text or ""
        tr = msg.find("translation")
        for child in list(tr):
            tr.remove(child)
        tr.text = None
        if msg.get("numerus") == "yes":
            forms = EN_PLURALS.get(src) if lang == "en" else ([T[src][col]] if src in T else None)
            if not forms:
                if lang != "en":
                    missing.append(src)
                tr.set("type", "unfinished")
                continue
            for f in forms:
                ET.SubElement(tr, "numerusform").text = f
        else:
            if lang == "en":
                tr.text = src
            elif src in T:
                tr.text = T[src][col]
            else:
                missing.append(src)
                tr.set("type", "unfinished")
                continue
        tr.attrib.pop("type", None)
    tree.write(ts_path, encoding="utf-8", xml_declaration=True)
    return missing


def main() -> int:
    os.makedirs(OUT, exist_ok=True)
    sources = sorted(glob.glob(os.path.join(APP, "p2pstream", "qml", "*.qml"))) + [
        os.path.join(APP, "p2pstream", "tray.py")]
    rel = [os.path.relpath(s, APP) for s in sources]
    problems = 0
    for lang in ["en"] + LANGS:
        ts = os.path.join(OUT, f"p2pstream_{lang}.ts")
        run("pyside6-lupdate", *rel, "-no-obsolete", "-target-language", lang, "-ts", os.path.relpath(ts, APP))
        missing = fill(ts, lang)
        run("pyside6-lrelease", os.path.relpath(ts, APP), "-qm", os.path.relpath(ts[:-3] + ".qm", APP))
        if missing:
            problems += len(missing)
            print(f"{lang}: {len(missing)} missing:", *("  " + m for m in sorted(set(missing))), sep="\n")
        else:
            print(f"{lang}: ok")
    unused = set(T) - {m.find("source").text for m in ET.parse(os.path.join(OUT, "p2pstream_th.ts")).getroot().iter("message")}
    if unused:
        print("unused rows in translations.py:", *sorted(unused), sep="\n  ")
    return 1 if ("--check" in sys.argv and problems) else 0


if __name__ == "__main__":
    sys.exit(main())
