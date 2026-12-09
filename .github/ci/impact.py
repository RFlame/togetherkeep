"""Select repository checks from the trees actually compared by CI."""

import json
import os
from pathlib import Path
import subprocess
import sys


CLIENTS = {
    "TogetherKeepAndroid": "android",
    "TogetherKeepiOS": "ios",
    "TogetherKeepHarmony": "harmony",
}
API_CHECKS = set(CLIENTS.values()) | {"backend"}
ALL = API_CHECKS | {"generator"}
DOCUMENTATION = {"README.md", "service/README.md"} | {
    f"{project}/{filename}"
    for project in CLIENTS
    for filename in ("README.md", "ARCHITECTURE.md")
}


def checks_for(paths):
    checks = set()
    for path in paths:
        root = path.split("/", 1)[0]
        if path in DOCUMENTATION or root in {"docs", "design"}:
            continue
        if root in CLIENTS:
            checks.add(CLIENTS[root])
        elif root in {"service", "contracts"}:
            checks.update(API_CHECKS)
        elif root == "tests":
            checks.update({"backend", "generator"})
        elif root in {"bin", "templates"}:
            checks.add("generator")
        else:
            # CI, root config and unclassified paths may affect every check.
            return ALL.copy()
    return checks


def git(*args):
    return subprocess.check_output(["git", *args])


def changed_paths(event_name, event, branch_base=None):
    if event_name == "pull_request":
        # Checkout is GitHub's synthetic merge. Its first parent is the exact
        # base tree used for that merge, including any base-only changes.
        parents = git("rev-list", "--parents", "-n", "1", "HEAD").decode().split()
        if len(parents) != 3 or parents[2] != event["pull_request"]["head"]["sha"]:
            raise ValueError("checkout is not the event's PR merge commit")
        base = parents[1]
    elif event_name == "push":
        base = git("merge-base", branch_base, "HEAD").decode().strip() if branch_base else event["before"]
    elif event_name == "merge_group":
        base = event["merge_group"]["base_sha"]
    else:
        raise ValueError("event has no supported comparison base")

    # Treat renames as a deletion plus an addition to cover both owners
    # even when the rename also rewrites the file. Handle arbitrary filenames.
    diff = git("diff", "--name-only", "--no-renames", "-z", base, "HEAD", "--")
    return [os.fsdecode(path) for path in diff.split(b"\0") if path]


def ios_smoke_selected(paths):
    return any(path.startswith("TogetherKeepiOS/") or
               path == ".github/workflows/ios-validation.yml" for path in paths)


def main():
    branch_base = os.environ.get("IMPACT_BRANCH_BASE")
    event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8"))
    try:
        paths = changed_paths(os.environ["GITHUB_EVENT_NAME"], event, branch_base)
    except (subprocess.CalledProcessError, KeyError, ValueError):
        print("::warning::The event baseline is unavailable; selecting all checks.")
        checks = ALL
        ios_smoke = True
    else:
        print("Changed paths:", json.dumps(paths))
        checks = checks_for(paths)
        ios_smoke = ios_smoke_selected(paths)

    print("Selected checks:", ", ".join(sorted(checks)) or "none")
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
        for check in sorted(ALL):
            print(f"{check}={str(check in checks).lower()}", file=output)
        print(f"ios_smoke={str(ios_smoke).lower()}", file=output)


if __name__ == "__main__":
    sys.exit(main())
