import base64
import json
import os
from pathlib import Path
import subprocess
import sys


REPOSITORY = os.environ["PRIVATE_REPOSITORY"]
ROOT = Path.cwd()


def api(endpoint, method="GET", payload=None):
    command = ["gh", "api", endpoint, "--method", method]
    input_data = None
    if payload is not None:
        command += ["--input", "-"]
        input_data = json.dumps(payload).encode()
    result = subprocess.run(command, check=True, capture_output=True, input=input_data)
    return json.loads(result.stdout)


def download():
    response = api(f"repos/{REPOSITORY}/contents/input/autovpn.deb")
    destination = ROOT / "input/autovpn.deb"
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(base64.b64decode(response["content"]))
    print(f"Downloaded private input: {destination.stat().st_size} bytes")


def upload():
    for local in sorted((ROOT / "output").iterdir()):
        if not local.is_file():
            continue
        remote = f"output/{local.name}"
        endpoint = f"repos/{REPOSITORY}/contents/{remote}"
        try:
            sha = api(endpoint)["sha"]
        except subprocess.CalledProcessError:
            sha = None
        payload = {
            "message": f"Update {remote}",
            "content": base64.b64encode(local.read_bytes()).decode(),
            "branch": "main",
        }
        if sha:
            payload["sha"] = sha
        response = api(endpoint, "PUT", payload)
        print(f"Uploaded private output: {remote} ({response['content']['sha']})")


if len(sys.argv) != 2 or sys.argv[1] not in {"download", "upload"}:
    raise SystemExit("Usage: private_io.py download|upload")
if sys.argv[1] == "download":
    download()
else:
    upload()
