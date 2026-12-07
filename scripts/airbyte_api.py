"""Petit client pour l'API d'Airbyte (instance locale abctl).

Les identifiants applicatifs sont lus via `abctl local credentials` et ne sont
jamais écrits sur disque ni affichés.
"""
import json
import os
import re
import subprocess
import urllib.request
from pathlib import Path

AIRBYTE_URL = os.environ.get("AIRBYTE_URL", "http://localhost:8000")
ROOT = Path(__file__).resolve().parent.parent


def load_env() -> dict:
    env = {}
    for line in (ROOT / ".env").read_text().splitlines():
        line = line.strip()
        if line and not line.startswith("#") and "=" in line:
            k, v = line.split("=", 1)
            env[k] = v
    return env


def _credentials() -> tuple[str, str]:
    abctl = os.path.expanduser("~/.local/bin/abctl")
    out = subprocess.run(
        [abctl, "local", "credentials"], capture_output=True, text=True,
        env={**os.environ, "DO_NOT_TRACK": "1"}, check=True,
    ).stdout
    out = re.sub(r"\x1b\[[0-9;]*m", "", out)
    cid = re.search(r"Client-Id:\s*(\S+)", out).group(1)
    secret = re.search(r"Client-Secret:\s*(\S+)", out).group(1)
    return cid, secret


_TOKEN = None


def token() -> str:
    global _TOKEN
    if _TOKEN is None:
        cid, secret = _credentials()
        body = {"client_id": cid, "client_secret": secret, "grant-type": "client_credentials"}
        _TOKEN = _raw("POST", "/api/v1/applications/token", body, auth=False)["access_token"]
    return _TOKEN


def _raw(method: str, path: str, body=None, auth=True):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(AIRBYTE_URL + path, data=data, method=method)
    req.add_header("Content-Type", "application/json")
    req.add_header("Accept", "application/json")
    if auth:
        req.add_header("Authorization", f"Bearer {token()}")
    try:
        with urllib.request.urlopen(req, timeout=300) as r:
            txt = r.read().decode()
            return json.loads(txt) if txt else {}
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"{method} {path} -> {e.code}: {e.read().decode()[:2000]}") from None


def api(method: str, path: str, body=None):
    return _raw(method, path, body)
