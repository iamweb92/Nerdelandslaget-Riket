"""Uploads a zip to the CurseForge project as a release for WoW: Forever.

    CF_API_TOKEN=... python3 tools/curseforge_upload.py <zip> <display name> <changelog>

The token is a CurseForge API token (https://legacy.curseforge.com/account/api-tokens); the
daily update job reads it from the repository secret CF_API_TOKEN and never prints it.
CF_GAME_VERSION picks the game version by name (default 1.60.1, WoW: Forever).
"""

import json
import os
import sys
import urllib.request
import uuid

API = "https://wow.curseforge.com/api"
PROJECT = 1832628


def get(path, token):
    req = urllib.request.Request(API + path, headers={"X-Api-Token": token})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)


def game_version(token, name):
    versions = [v for v in get("/game/versions", token) if v.get("name") == name]
    if not versions:
        sys.exit(f"CurseForge has no game version named {name}")
    if len(versions) > 1:   # the same number in several game types: take WoW: Forever's
        types = {t["id"]: t.get("name", "") for t in get("/game/version-types", token)}
        forever = [v for v in versions if "forever" in types.get(v.get("gameVersionTypeID"), "").lower()]
        versions = forever or versions
    return versions[0]["id"]


def upload(token, path, display, changelog, version_id):
    metadata = {
        "changelog": changelog,
        "changelogType": "markdown",
        "displayName": display,
        "gameVersions": [version_id],
        "releaseType": "release",
    }
    boundary = uuid.uuid4().hex
    with open(path, "rb") as f:
        data = f.read()
    body = (
        f"--{boundary}\r\nContent-Disposition: form-data; name=\"metadata\"\r\n\r\n".encode()
        + json.dumps(metadata).encode()
        + f"\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; "
          f"filename=\"{os.path.basename(path)}\"\r\nContent-Type: application/zip\r\n\r\n".encode()
        + data
        + f"\r\n--{boundary}--\r\n".encode()
    )
    req = urllib.request.Request(
        f"{API}/projects/{PROJECT}/upload-file",
        data=body,
        headers={"X-Api-Token": token, "Content-Type": f"multipart/form-data; boundary={boundary}"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=300) as r:
        return json.load(r)


def main():
    token = os.environ.get("CF_API_TOKEN", "")
    if not token:
        sys.exit("CF_API_TOKEN is not set")
    path, display, changelog = sys.argv[1], sys.argv[2], sys.argv[3]
    version_id = game_version(token, os.environ.get("CF_GAME_VERSION", "1.60.1"))
    result = upload(token, path, display, changelog, version_id)
    print("uploaded to CurseForge, file id", result.get("id"))


if __name__ == "__main__":
    main()
