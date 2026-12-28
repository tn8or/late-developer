#!/usr/bin/env python3
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

"""What's new since the last external TestFlight build (docs/changelog/README.md).

  changelog.py show                      the text of the next build
  changelog.py check [BASE]              are the files right, and does what
                                         changed since BASE have a line?
  changelog.py external BUILD SHA DATE   BUILD is now the external one
  changelog.py publish                   write the text on an uploaded build
  changelog.py app                       the list as the app reads it, for PLATFORM

A line belongs to the list when its file isn't in the last external build's
commit, so the whole git history is needed.

publish needs PLATFORM (iPhone or Mac), BUILD_NUMBER, ASC_KEY_PATH, ASC_KEY_ID
and ASC_ISSUER_ID. It uses only Python and openssl, so nothing is downloaded
next to the key.
"""

import base64
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

FOLDER = "docs/changelog"
EXTERNAL = f"{FOLDER}/external-builds.txt"
BUNDLE_ID = "dk.latedeveloper.app"
API = "https://api.appstoreconnect.apple.com"
PLATFORMS = {"iPhone": "IOS", "Mac": "MAC_OS"}
LIMIT = 4000  # Apple's, in bytes
WAIT = 45 * 60  # Apple needs 10-30 minutes before a build can be found
APP = ("LateDeveloper/", "LateDeveloperKit/Sources/")
TEXT = {
    "da": ("Nyt siden sidste eksterne version (build {}):",
           "Der er ikke noget nyt at se siden sidste eksterne version (build {}).",
           "- og {} ting mere"),
    "en": ("New since the last external version (build {}):",
           "Nothing new to see since the last external version (build {}).",
           "- and {} more"),
}


def git(*args: str) -> str:
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


def read(path: str) -> str:
    with open(path, encoding="utf-8") as f:
        return f.read()


def parse(text: str) -> dict[str, str]:
    """The fields of one file. Raises ValueError with what is wrong."""
    fields: dict[str, str] = {}
    for line in text.splitlines():
        if not line.strip():
            continue
        name, colon, value = line.partition(":")
        name, value = name.strip(), value.strip()
        if not colon or name not in ("da", "en", "only"):
            raise ValueError(f"every line starts with da:, en: or only:, not {line!r}")
        if name in fields:
            raise ValueError(f"{name}: is there twice")
        fields[name] = value
    for lang in ("da", "en"):
        if not fields.get(lang):
            raise ValueError(f"{lang}: is missing")
        if re.search("[<\u2600-\u27bf\ufe0f\U0001f000-\U0001faff]", fields[lang]):
            raise ValueError(f"{lang}: has an emoji or a <, which Apple refuses")
    if "only" in fields and fields["only"] not in PLATFORMS:
        raise ValueError("only: is iPhone or Mac")
    return fields


def external() -> tuple[str, str]:
    """Build number and commit of the last external build."""
    lines = [line.split() for line in read(EXTERNAL).splitlines() if line.strip() and line[0] != "#"]
    for line in lines:
        if len(line) != 3 or not line[0].isdigit() or not re.fullmatch("[0-9a-f]{40}", line[1]):
            raise ValueError(f"{EXTERNAL}: expected build, full commit and date, not {' '.join(line)!r}")
    return lines[-1][0], lines[-1][1]


def is_line(path: str) -> bool:
    return path.startswith(f"{FOLDER}/") and path.endswith(".md") and path != f"{FOLDER}/README.md"


def added(base: str, head: str = "HEAD") -> list[str]:
    # Without renames, or a line that looks like an older one would count as moved.
    return [p for p in git("diff", "--name-only", "--no-renames", "--diff-filter=A", base, head).splitlines() if is_line(p)]


def changes(base: str) -> list[dict[str, str]]:
    """The lines since base, newest first."""
    paths = sorted(added(base))
    paths.sort(key=lambda p: int(git("log", "-1", "--format=%ct", "--", p)), reverse=True)
    return [parse(read(p)) for p in paths]


def compose(lang: str, build: str, lines: list[str], always: str) -> str:
    """The text for one language. What doesn't fit is left out, oldest first."""
    heading, nothing, more = (t for t in TEXT[lang])
    for kept in range(len(lines), -1, -1):
        shown = [f"- {line}" for line in lines[:kept]]
        if kept < len(lines):
            shown.append(more.format(len(lines) - kept))
        top = "\n".join([heading.format(build), "", *shown]) if lines else nothing.format(build)
        text = f"{top}\n\n{always.strip()}"
        if len(text.encode()) <= LIMIT:
            return text
    raise ValueError(f"always.{lang}.txt is too long for Apple")


def texts(platform: str) -> dict[str, str]:
    build, commit = external()
    mine = [c for c in changes(commit) if c.get("only", platform) == platform]
    return {lang: compose(lang, build, [c[lang] for c in mine], read(f"{FOLDER}/always.{lang}.txt")) for lang in TEXT}


def for_app(platform: str) -> str:
    """What LateDeveloper/Screens/WhatsNew.swift reads."""
    build, commit = external()
    mine = [{lang: c[lang] for lang in TEXT} for c in changes(commit) if c.get("only", platform) == platform]
    return json.dumps({"since": build, "changes": mine}, ensure_ascii=False, indent=1)


def without_line(commit: str) -> list[str]:
    """Merges since commit that changed the app and added no line."""
    found = []
    for merge in git("log", "--first-parent", "--merges", "--format=%H %s", f"{commit}..HEAD").splitlines():
        sha, subject = merge.split(" ", 1)
        changed = git("diff", "--name-only", f"{sha}^1", sha).splitlines()
        if any(p.startswith(APP) for p in changed) and not added(f"{sha}^1", sha):
            found.append(subject)
    return found


def summary() -> str:
    all_texts = {p: texts(p) for p in PLATFORMS}
    out = []
    for platform, by_lang in all_texts.items():
        if platform == "Mac" and by_lang == all_texts["iPhone"]:
            continue
        name = "iPhone and Mac" if all_texts["iPhone"] == all_texts["Mac"] else platform
        out += [f"### What to Test, {name}, {lang}\n\n{text}\n" for lang, text in by_lang.items()]
    missing = without_line(external()[1])
    if missing:
        out.append("### Changed the app, but has no line\n\n" + "\n".join(f"- {m}" for m in missing) + "\n")
    return "\n".join(out)


def check(base: str | None) -> int:
    bad = 0
    try:
        external()
    except ValueError as e:
        print(f"::error::{e}")
        bad = 1
    for path in git("ls-files", FOLDER).splitlines():
        if is_line(path):
            try:
                parse(read(path))
            except ValueError as e:
                print(f"::error file={path}::{e}")
                bad = 1
    if base and not bad:
        changed = git("diff", "--name-only", f"{base}...HEAD").splitlines()
        if any(p.startswith(APP) for p in changed) and not added(git("merge-base", base, "HEAD").strip()):
            print("::warning::The app has changed, but docs/changelog has no new line. "
                  "Add one if a tester can notice it (docs/changelog/README.md).")
    return bad


def mark_external(build: str, sha: str, date: str) -> None:
    last, _ = external()
    if not build.isdigit() or int(build) <= int(last):
        raise ValueError(f"The build must be a number above {last}.")
    if not re.fullmatch("[0-9a-f]{40}", sha):
        raise ValueError("The commit must be the full one, 40 characters.")
    git("merge-base", "--is-ancestor", sha, "HEAD")
    with open(EXTERNAL, "a", encoding="utf-8") as f:
        f.write(f"{build:<8} {sha}  {date}\n")


def b64(data: bytes) -> bytes:
    return base64.urlsafe_b64encode(data).rstrip(b"=")


def raw_signature(der: bytes) -> bytes:
    """openssl's ECDSA signature (DER) as the 64 bytes a token wants."""
    assert der[0] == 0x30
    out, at = b"", 2
    for _ in range(2):
        assert der[at] == 0x02
        size = der[at + 1]
        out += der[at + 2:at + 2 + size].lstrip(b"\0").rjust(32, b"\0")
        at += 2 + size
    return out


def token() -> str:
    now = int(time.time())
    header = {"alg": "ES256", "kid": os.environ["ASC_KEY_ID"], "typ": "JWT"}
    claims = {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}
    body = b64(json.dumps(header).encode()) + b"." + b64(json.dumps(claims).encode())
    der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", os.environ["ASC_KEY_PATH"]],
                         input=body, check=True, capture_output=True).stdout
    return (body + b"." + b64(raw_signature(der))).decode()


def call(method: str, path: str, query: dict | None = None, body: dict | None = None) -> dict:
    url = f"{API}{path}" + (f"?{urllib.parse.urlencode(query)}" if query else "")
    request = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body else None)
    request.add_header("Authorization", f"Bearer {token()}")
    request.add_header("Content-Type", "application/json")
    for attempt in range(4):
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                return json.load(response)
        except urllib.error.HTTPError as e:
            if e.code < 500 and e.code != 429 or attempt == 3:
                raise RuntimeError(f"{method} {path}: {e.code} {e.read().decode(errors='replace')}") from e
        except urllib.error.URLError:
            if attempt == 3:
                raise
        time.sleep(10 * (attempt + 1))
    raise AssertionError


def find_build(platform: str, number: str) -> str:
    app = call("GET", "/v1/apps", {"filter[bundleId]": BUNDLE_ID})["data"][0]["id"]
    until = time.time() + WAIT
    while True:
        found = call("GET", "/v1/builds", {
            "filter[app]": app,
            "filter[version]": number,
            "filter[preReleaseVersion.platform]": PLATFORMS[platform],
            "filter[processingState]": "PROCESSING,FAILED,INVALID,VALID",
        })["data"]
        if found:
            return found[0]["id"]
        if time.time() > until:
            raise RuntimeError(f"Build {number} for {platform} hasn't shown up in App Store Connect.")
        print(f"Build {number} for {platform} isn't there yet.", flush=True)
        time.sleep(30)


def publish(platform: str, number: str) -> None:
    wanted = texts(platform)
    build = find_build(platform, number)
    existing = call("GET", f"/v1/builds/{build}/betaBuildLocalizations")["data"]
    # Every language already there gets the text, and Danish and English are added if missing.
    locales = {e["attributes"]["locale"]: e["id"] for e in existing}
    for lang, locale in (("da", "da"), ("en", "en-US")):
        if not any(have.split("-")[0] == lang for have in locales):
            locales[locale] = ""
    for locale, known in locales.items():
        text = wanted["da" if locale.split("-")[0] == "da" else "en"]
        if known:
            call("PATCH", f"/v1/betaBuildLocalizations/{known}", body={"data": {
                "type": "betaBuildLocalizations", "id": known, "attributes": {"whatsNew": text}}})
        else:
            call("POST", "/v1/betaBuildLocalizations", body={"data": {
                "type": "betaBuildLocalizations", "attributes": {"locale": locale, "whatsNew": text},
                "relationships": {"build": {"data": {"type": "builds", "id": build}}}}})
        print(f"Build {number} for {platform}: What to Test is written in {locale}.")


def main(args: list[str]) -> int:
    os.chdir(git("rev-parse", "--show-toplevel").strip())
    try:
        match args:
            case ["show"]:
                print(summary())
            case ["check"]:
                return check(None)
            case ["check", base]:
                return check(base)
            case ["external", build, sha, date]:
                mark_external(build, sha, date)
            case ["publish"]:
                publish(os.environ["PLATFORM"], os.environ["BUILD_NUMBER"])
            case ["app"]:
                print(for_app(os.environ["PLATFORM"]))
            case _:
                print(__doc__, file=sys.stderr)
                return 2
    except (ValueError, RuntimeError) as e:
        print(f"::error::{e}", file=sys.stderr)
        return 1
    except subprocess.CalledProcessError as e:
        print(f"::error::{' '.join(e.cmd[:3])} failed. {e.stderr}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
