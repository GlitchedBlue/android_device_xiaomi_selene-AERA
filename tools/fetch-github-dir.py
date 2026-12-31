#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Fetch one pinned directory of a GitHub repository without cloning it."""
import base64
import json
import os
import sys
import urllib.request


def main():
    if len(sys.argv) != 5:
        raise SystemExit("usage: fetch-github-dir.py REPO COMMIT SUBDIR DEST")
    repo, commit, subdir, dest = sys.argv[1:]
    prefix = subdir.strip("/") + "/"
    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "aera-bridge-fetch",
    }
    token = os.environ.get("GITHUB_TOKEN")
    if token:
        headers["Authorization"] = "Bearer " + token

    def get(url):
        req = urllib.request.Request(url, headers=headers)
        with urllib.request.urlopen(req, timeout=60) as response:
            return response.read()

    api = "https://api.github.com/repos/%s" % repo
    tree = json.loads(get(api + "/git/trees/%s?recursive=1" % commit))
    if tree.get("truncated"):
        raise SystemExit("GitHub tree listing is truncated")
    count = 0
    for entry in tree["tree"]:
        path = entry["path"]
        if entry["type"] != "blob" or not path.startswith(prefix):
            continue
        blob = json.loads(get(api + "/git/blobs/" + entry["sha"]))
        data = base64.b64decode(blob["content"])
        out = os.path.join(dest, path[len(prefix):])
        os.makedirs(os.path.dirname(out), exist_ok=True)
        with open(out, "wb") as handle:
            handle.write(data)
        if entry.get("mode") == "100755":
            os.chmod(out, 0o755)
        count += 1
    if not count:
        raise SystemExit("no files found under %s in %s@%s" % (prefix, repo, commit))
    print("fetched %d files from %s@%s:%s" % (count, repo, commit[:12], subdir))


if __name__ == "__main__":
    main()
