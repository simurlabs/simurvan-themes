#!/usr/bin/env python3
"""The checks this repository runs on itself, besides `simurvan theme check`.

    tools/check.py                    every theme, and the whole repository
    tools/check.py themes/nord ...    only these themes, and the repository
    tools/check.py --no-films ...     skip the films (no ffprobe needed)
    tools/check.py --names-only       only the repository-wide name check

A theme folder holds exactly what the desktop reads and nothing else:

    themes/<name>/theme.toml
    themes/<name>/wallpapers/<picture>.jpg|.jpeg|.png
    themes/<name>/backgrounds/intros/<film>.mp4
    themes/<name>/backgrounds/loops/<film>.mp4

Every file is plain data: no links, no executable bit, none over 30 MB.
`name` in theme.toml is the folder's name. A film is one H.264 video
stream in BT.709 colour and nothing else (no sound).

The repository as a whole names no other operating system, in any tracked
file's text or path. The names are written below only as hex, so this file
does not name them either.

Every problem is printed; the exit status is 1 when there was one.
Needs Python 3.11 (tomllib), git, and ffprobe for the films.
"""
import json
import os
import re
import stat
import subprocess
import sys
import tomllib
import unicodedata

MAX_BYTES = 30_000_000
ALLOWED = re.compile(
    r"^(theme\.toml"
    r"|wallpapers/[a-z0-9][a-z0-9._-]*\.(jpg|jpeg|png)"
    r"|backgrounds/(intros|loops)/[a-z0-9][a-z0-9._-]*\.mp4)$"
)
NAME = re.compile(r"^[a-z0-9][a-z0-9-]*$")

problems = []


def bad(msg):
    problems.append(msg)
    print(f"error: {msg}")


def h(x):
    return bytes.fromhex(x).decode()


# Other operating systems, as hex (one regex each, matched as words,
# case-insensitively unless noted).
DENY = [h(x) for x in (
    "5c626f6d61726368795c62",
    "5c62636f736d69635c62",
    "5c6273797374656d37365c62",
    "64656269616e",
    "7562756e7475",
    "6665646f7261",
    "726564203f686174",
    "5c627268656c5c62",
    "5c6263656e746f735c62",
    "5c62726f636b79206c696e75785c62",
    "5c62616c6d616c696e75785c62",
    "6f70656e73757365",
    "5c62737573655c62",
    "5c62736c65735c62",
    "5c626e69786f735c62",
    "63616368796f737c656e646561766f753f72203f6f737c6d616e6a61726f7c6761727564617c61727469787c5c626172636f6c696e75785c627c5c62626c756566696e5c627c62617a7a697465",
    "5c62706f70213f5f6f735c62",
    "6c696e7578206d696e74",
    "656c656d656e74617279203f6f73",
    "5c627a6f72696e",
    "5c6267656e746f6f5c62",
    "736c61636b77617265",
    "5c62616c70696e655c62",
    "766f6964206c696e7578",
    "5c62736f6c75735c62",
    "5c626b616c69206c696e75785c62",
    "5c6271756265735c62",
    "5c6264656570696e5c62",
    "636c656172206c696e7578",
    "5c62737465616d203f6f735c62",
    "706f73746d61726b65746f73",
    "726173706269616e7c726173706265727279207069206f73",
    "5c6261736168695c62",
    "5c6228667265657c6f70656e7c6e6574296273645c62",
    "5c626d6163203f6f735c627c5c626f73203f785c627c5c6264617277696e5c62",
    "5c62616e64726f69645c62",
    "5c626368726f6d65203f6f735c62",
    "5c6277696e283f3a646f7773293f203f315b30315d5c62",
)]
DENY_RX = [re.compile(p, re.IGNORECASE) for p in DENY]
# Matched with their capitals only.
DENY_RX += [re.compile(h(x)) for x in ("5c6257696e646f77737c5c6257494e444f57535c62", "5c6228694f537c695061644f53295c62")]
# What workflows must name verbatim: GitHub's runner label.
ALLOW = [(".github/workflows/", re.compile(r"runs-on: " + h("7562756e7475") + r"-latest\b"))]


def names_in(text):
    text = "".join(c for c in unicodedata.normalize("NFKC", text) if unicodedata.category(c) != "Cf")
    return any(rx.search(text) for rx in DENY_RX)


def check_names():
    files = subprocess.run(["git", "ls-files", "-z"], check=True, capture_output=True).stdout.decode()
    for path in filter(None, files.split("\0")):
        if names_in(path):
            bad(f"{path}: the path names another operating system")
        if path == "tools/check.py" or not os.path.isfile(path):
            continue
        with open(path, "rb") as f:
            raw = f.read()
        if b"\0" in raw[:8192]:
            continue
        for n, line in enumerate(raw.decode("utf-8", "replace").splitlines(), 1):
            for prefix, rx in ALLOW:
                if path.startswith(prefix):
                    line = rx.sub(" ", line)
            if names_in(line):
                bad(f"{path}:{n}: names another operating system")


def check_film(path):
    try:
        out = subprocess.run(
            ["ffprobe", "-v", "error", "-show_entries",
             "stream=codec_type,codec_name,color_space,color_primaries,color_transfer",
             "-of", "json", path],
            check=True, capture_output=True, text=True).stdout
    except FileNotFoundError:
        bad("ffprobe is not installed: the films cannot be checked (or pass --no-films)")
        return
    except subprocess.CalledProcessError as e:
        bad(f"{path}: ffprobe cannot read it: {e.stderr.strip()}")
        return
    streams = json.loads(out).get("streams", [])
    kinds = [s.get("codec_type") for s in streams]
    if "audio" in kinds:
        bad(f"{path}: has sound; a film is silent")
    video = [s for s in streams if s.get("codec_type") == "video"]
    if len(video) != 1 or len(streams) != 1:
        bad(f"{path}: must be exactly one video stream, has {kinds}")
        return
    v = video[0]
    if v.get("codec_name") != "h264":
        bad(f"{path}: codec {v.get('codec_name')}, must be h264")
    for key in ("color_space", "color_primaries", "color_transfer"):
        if v.get(key) != "bt709":
            bad(f"{path}: {key} is {v.get(key, 'unset')}, must be bt709")


def check_theme(folder, films):
    name = os.path.basename(os.path.normpath(folder))
    if not NAME.match(name):
        bad(f"{folder}: a theme's folder name is lowercase letters, digits and '-'")
    toml = os.path.join(folder, "theme.toml")
    if not os.path.isfile(toml):
        bad(f"{folder}: has no theme.toml")
    else:
        try:
            with open(toml, "rb") as f:
                data = tomllib.load(f)
            if data.get("name") != name:
                bad(f"{toml}: name is {data.get('name')!r}, must be the folder's name {name!r}")
        except tomllib.TOMLDecodeError as e:
            bad(f"{toml}: not TOML: {e}")
    for root, dirs, files in os.walk(folder):
        for d in dirs:
            if os.path.islink(os.path.join(root, d)):
                bad(f"{os.path.join(root, d)}: a link; a theme holds plain files only")
        for fname in files:
            p = os.path.join(root, fname)
            rel = os.path.relpath(p, folder)
            st = os.lstat(p)
            if stat.S_ISLNK(st.st_mode):
                bad(f"{p}: a link; a theme holds plain files only")
                continue
            if not ALLOWED.match(rel):
                bad(f"{p}: not a file a theme holds (theme.toml, wallpapers/*.jpg|png, backgrounds/intros|loops/*.mp4)")
                continue
            if st.st_mode & 0o111:
                bad(f"{p}: executable; theme files are data (mode 644)")
            if st.st_size > MAX_BYTES:
                bad(f"{p}: {st.st_size} bytes, over the {MAX_BYTES} limit")
            if films and rel.endswith(".mp4"):
                check_film(p)


def main(argv):
    films = "--no-films" not in argv
    folders = [a for a in argv if a and not a.startswith("--")]
    os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
    if "--names-only" in argv:
        folders = []
    elif not folders:
        folders = sorted(os.path.join("themes", d) for d in os.listdir("themes")
                         if os.path.isdir(os.path.join("themes", d)))
    for folder in folders:
        if not os.path.isdir(folder):
            bad(f"{folder}: no such theme folder")
            continue
        check_theme(folder, films)
        print(f"{folder}: checked")
    check_names()
    if problems:
        print(f"{len(problems)} problem(s)")
        return 1
    print("ok")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
