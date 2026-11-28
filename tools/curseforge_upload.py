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


def empty_upload(token):
    """Sends the project an upload with no file and empty metadata, which CurseForge can only
    refuse: as unauthorised if it doesn't take the token, as a bad request if it does. Returns
    the HTTP status and the start of CurseForge's answer."""
    boundary = uuid.uuid4().hex
    body = (f"--{boundary}\r\nContent-Disposition: form-data; name=\"metadata\"\r\n\r\n{{}}"
            f"\r\n--{boundary}--\r\n").encode()
    req = urllib.request.Request(
        f"{API}/projects/{PROJECT}/upload-file", data=body, method="POST",
        headers={"X-Api-Token": token, "Content-Type": f"multipart/form-data; boundary={boundary}"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.status, r.read(300).decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read(300).decode("utf-8", "replace")


def check(token, name):
    """Asks CurseForge whether it takes the token for the project and has the game version.
    Uploads nothing: the one upload it sends has no file in it."""
    version_id = game_version(token, name)
    types = {t["id"]: t.get("name", "") for t in get("/game/version-types", token)}
    version = next(v for v in get("/game/versions", token) if v["id"] == version_id)
    print(f"game version: {version['name']} (id {version_id}, type "
          f"{types.get(version.get('gameVersionTypeID'), '?')})")
    # The game version list is public, so the token is tested where it matters: uploading to the
    # project. A made-up token (shaped like a real one) must be refused there, or the real one's
    # answer would prove nothing.
    fake, fake_says = empty_upload(str(uuid.uuid4()))
    real, real_says = empty_upload(token)
    print(f"made-up token: HTTP {fake} {fake_says!r}")
    print(f"real token:    HTTP {real} {real_says!r}")
    if real in (401, 403):
        sys.exit("CurseForge refused the token for the project. Make a new one and replace the secret.")
    if fake not in (401, 403):
        sys.exit("CurseForge didn't refuse a made-up token either, so this check can't tell whether the real one works.")
    if real != 400:
        sys.exit(f"Unexpected answer to the real token (HTTP {real}); look at it before trusting the upload.")
    print(f"CurseForge takes the token for project {PROJECT}. Nothing was uploaded.")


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
