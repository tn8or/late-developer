# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

"""Says whether a change needs the iPhone job (ci.yml).

Reads changed file paths, one per line, on stdin and prints "app=true" or
"app=false" (the format of $GITHUB_OUTPUT), with the reason on stderr. With
no paths at all it says true: when in doubt, test.

Only files that can't change the app skip the job: the website and the
Android app with their workflows, and the docs. Everything else runs it, including ci/ and any
other workflow.
"""

import sys

# Folders (ending in /) and files that never affect the app.
NOT_APP = (
    "site/",
    ".github/workflows/site.yml",
    "android/",
    ".github/workflows/android.yml",
    "docs/",
    "README.md",
)


def affects_app(path: str) -> bool:
    return not any(path.startswith(p) if p.endswith("/") else path == p for p in NOT_APP)


def main() -> None:
    paths = [line.strip() for line in sys.stdin if line.strip()]
    app = [p for p in paths if affects_app(p)]
    if not paths:
        print("No changed files found: running everything.", file=sys.stderr)
    elif app:
        print(f"iPhone job needed for: {', '.join(app[:10])}{' ...' if len(app) > 10 else ''}", file=sys.stderr)
    else:
        print(f"All {len(paths)} changed files are website, Android or docs only: skipping the iPhone job.", file=sys.stderr)
    print(f"app={'true' if app or not paths else 'false'}")


if __name__ == "__main__":
    main()
