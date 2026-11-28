"""Uploads a zip to the CurseForge project as a release for WoW: Forever.

    CF_API_TOKEN=... python3 tools/curseforge_upload.py <zip> <display name> <changelog>
    CF_API_TOKEN=... python3 tools/curseforge_upload.py --check     (uploads nothing)

The token is a CurseForge API token (https://legacy.curseforge.com/account/api-tokens); the
daily update job reads it from the repository secret CF_API_TOKEN and never prints it.
CF_GAME_VERSION picks the game version by name (default 1.60.1, WoW: Forever).
"""

import json
import os
import sys
import urllib.error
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


def check(token, name):
    """Asks CurseForge whether it takes the token and has the game version; uploads nothing."""
    # A made-up token must be refused, or a working call with the real one would prove nothing.
    try:
        get("/game/versions", "not-a-real-token-" + uuid.uuid4().hex)
        refuses_fake = False
    except urllib.error.HTTPError as e:
        refuses_fake = e.code in (401, 403)
    try:
        version_id = game_version(token, name)
    except urllib.error.HTTPError as e:
        sys.exit(f"CurseForge refused the token: HTTP {e.code}. Make a new one and replace the secret.")
    types = {t["id"]: t.get("name", "") for t in get("/game/version-types", token)}
    version = next(v for v in get("/game/versions", token) if v["id"] == version_id)
    print(f"game version: {version['name']} (id {version_id}, type "
          f"{types.get(version.get('gameVersionTypeID'), '?')}), project {PROJECT}")
    if not refuses_fake:
        sys.exit("CurseForge answered a made-up token too, so this check can't tell whether the real one works.")
    print("CurseForge takes the token. Nothing was uploaded.")


def main():
    token = os.environ.get("CF_API_TOKEN", "")
    if not token:
        sys.exit("CF_API_TOKEN is not set")
    if sys.argv[1:] == ["--check"]:
        return check(token, os.environ.get("CF_GAME_VERSION", "1.60.1"))
    path, display, changelog = sys.argv[1], sys.argv[2], sys.argv[3]
    version_id = game_version(token, os.environ.get("CF_GAME_VERSION", "1.60.1"))
    result = upload(token, path, display, changelog, version_id)
    print("uploaded to CurseForge, file id", result.get("id"))


if __name__ == "__main__":
    main()
