#!/usr/bin/env python3
"""Pushes a built server image to Edgegap and makes the version clients ask for.

    EDGEGAP_API_TOKEN=... EDGEGAP_REGISTRY_USERNAME=... EDGEGAP_REGISTRY_TOKEN=... \\
        python3 server/release.py <local image> <version>

The version's name is the game's (0.1.<commits>), because a client asks for its
own (Scripts/game/match_servers.gd). The registry pair is the long-lived one
from Edgegap's dashboard, which their machines pull with; the push uses its own
short-lived one. Checked against a fake Edgegap by server/test_release.py.
"""

import json
import os
import subprocess
import sys
import urllib.error
import urllib.request

API = os.environ.get("EDGEGAP_API", "https://api.edgegap.com")
APP = "mitts"
IMAGE = "mitts-server"
# With the new one. The free tier holds two; a client whose version has gone
# plays on the leader's machine.
VERSIONS_KEPT = 2

VERSION = {
    # In 1024ths of a vCPU. Past 1.5 needs a paid plan. A 5v5 on less spends its
    # share and is paused for tens of ms at a time (docs/dedicated-server-plan.md,
    # §11). Edgegap gives memory at two to one; a server needs about 600 MB.
    "req_cpu": 2048,
    "req_memory": 4096,
    # A longer game with rematches ends here; the server stops itself long before.
    "max_duration": 240,
    # "always" would start another match in the container of a finished one.
    "restart_policy": "never",
    # Seconds to pull the image to a machine that has not run it yet.
    "time_to_deploy": 60,
    "verify_image": True,
    # A UDP port answers nothing to a readiness check until the game is up.
    "ports": [{"port": 24600, "protocol": "UDP", "name": "gameport", "to_check": False}],
}


def call(method, path, body=None, allow=()):
    """The answer's JSON, or None for a status in `allow`."""
    token = os.environ["EDGEGAP_API_TOKEN"].strip()
    # The dashboard hands it out with the word in front.
    if not token.lower().startswith("token "):
        token = "token " + token
    request = urllib.request.Request(
        API + path,
        method=method,
        data=None if body is None else json.dumps(body).encode(),
        headers={"Authorization": token, "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(request, timeout=60) as answer:
            text = answer.read()
            return json.loads(text) if text else {}
    except urllib.error.HTTPError as error:
        if error.code in allow:
            return None
        sys.exit(f"[release] {method} {path}: {error.code} {error.read().decode()[:500]}")


def push(local, version):
    """Pushes the image, and returns the registry, and its name there."""
    call("POST", "/v3/container-registry")
    creds = call("POST", "/v3/container-registry/short-lived-credentials",
                 {"label": f"mitts-{version}"})
    host = creds["registry_host"]
    name = f"{creds['project']}/{IMAGE}"
    remote = f"{host}/{name}:{version}"
    try:
        subprocess.run(["docker", "login", host, "-u", creds["username"], "--password-stdin"],
                       input=creds["secret"].encode(), check=True)
        subprocess.run(["docker", "tag", local, remote], check=True)
        subprocess.run(["docker", "push", remote], check=True)
    finally:
        call("DELETE", f"/v3/container-registry/short-lived-credentials/{creds['id']}", allow=(404,))
    return host, name


def build_number(name):
    last = name.rsplit(".", 1)[-1]
    return int(last) if last.isdigit() else -1


def make_room(version):
    """Deletes the oldest versions, and their images, until the new one fits."""
    listed = call("GET", f"/v1/app/{APP}/versions").get("versions", [])
    others = sorted((v for v in listed if v["name"] != version),
                    key=lambda v: build_number(v["name"]))
    for old in others[: max(0, len(others) - (VERSIONS_KEPT - 1))]:
        print(f"[release] deleting version {old['name']}")
        call("DELETE", f"/v1/app/{APP}/version/{old['name']}", allow=(404,))
        call("DELETE", f"/v1/container-registry/images/{IMAGE}/tags/{old['docker_tag']}", allow=(404,))


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    local, version = sys.argv[1:]
    if call("GET", f"/v1/app/{APP}", allow=(404,)) is None:
        call("POST", "/v1/app", {"name": APP, "is_active": True, "image": ""})
    if call("GET", f"/v1/app/{APP}/version/{version}", allow=(404,)) is not None:
        print(f"[release] version {version} is already there")
        return
    host, name = push(local, version)
    make_room(version)
    call("POST", f"/v1/app/{APP}/version", {
        **VERSION,
        "name": version,
        "docker_repository": host,
        "docker_image": name,
        "docker_tag": version,
        "private_username": os.environ["EDGEGAP_REGISTRY_USERNAME"],
        "private_token": os.environ["EDGEGAP_REGISTRY_TOKEN"],
    })
    print(f"[release] version {version} can be deployed")


if __name__ == "__main__":
    main()
