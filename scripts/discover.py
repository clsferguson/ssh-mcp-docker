"""List every stable upstream release at or after the current baseline."""
import json
import re
import urllib.request

BASELINE = (2, 34, 0)
API = "https://api.github.com/repos/tufantunc/ssh-mcp/releases"
tags = set()
for page in range(1, 101):
    request = urllib.request.Request(
        f"{API}?per_page=100&page={page}",
        headers={"Accept": "application/vnd.github+json",
                 "User-Agent": "ssh-mcp-docker-build"},
    )
    with urllib.request.urlopen(request, timeout=60) as response:
        releases = json.load(response)
    if not isinstance(releases, list):
        raise RuntimeError("Unexpected GitHub releases response")
    for release in releases:
        tag = release.get("tag_name", "")
        match = re.fullmatch(r"v(\d+)\.(\d+)\.(\d+)", tag)
        if match and not release.get("draft") and not release.get("prerelease"):
            version = tuple(map(int, match.groups()))
            if version >= BASELINE:
                tags.add(version)
    if len(releases) < 100:
        break
else:
    raise RuntimeError("Release pagination exceeded safety limit")
if not tags:
    raise RuntimeError("No eligible stable upstream releases found")
for version in sorted(tags):
    print("v" + ".".join(map(str, version)))
