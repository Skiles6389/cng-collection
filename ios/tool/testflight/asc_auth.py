#!/usr/bin/env python3
"""Shared App Store Connect API auth (JWT) and HTTP helpers.

Needs only Python 3 and openssl. Nothing secret is printed.
"""
from __future__ import annotations

import base64
import json
import os
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.appstoreconnect.apple.com/v1"


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(signature: bytes) -> bytes:
    """openssl writes an ECDSA signature as two numbers wrapped in ASN.1.
    A token wants the two numbers alone, 32 bytes each."""

    def read_length(at):
        first = signature[at]
        if first < 0x80:
            return first, at + 1
        count = first & 0x7F
        return int.from_bytes(signature[at + 1 : at + 1 + count], "big"), at + 1 + count

    if signature[0] != 0x30:
        raise ValueError("not an ECDSA signature")
    _, at = read_length(1)
    numbers = []
    for _ in range(2):
        if signature[at] != 0x02:
            raise ValueError("not an ECDSA signature")
        length, at = read_length(at + 1)
        numbers.append(int.from_bytes(signature[at : at + length], "big"))
        at += length
    return b"".join(n.to_bytes(32, "big") for n in numbers)


def make_token(key_id: str, issuer_id: str, key_path: str, now=None) -> str:
    """A short-lived token for the App Store Connect API (ES256)."""
    now = int(time.time() if now is None else now)
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    claims = {
        "iss": issuer_id,
        "iat": now,
        "exp": now + 10 * 60,
        "aud": "appstoreconnect-v1",
    }
    signed = (
        b64url(json.dumps(header, separators=(",", ":")).encode())
        + "."
        + b64url(json.dumps(claims, separators=(",", ":")).encode())
    )
    result = subprocess.run(
        ["openssl", "dgst", "-sha256", "-sign", key_path],
        input=signed.encode(),
        capture_output=True,
    )
    if result.returncode != 0:
        raise SystemExit(
            "::error::The App Store Connect key could not be used to sign. "
            "ASC_KEY_P8 must be the whole text of the .p8 file, from "
            "-----BEGIN PRIVATE KEY----- to -----END PRIVATE KEY-----."
        )
    return signed + "." + b64url(der_to_raw(result.stdout))


def env_credentials() -> tuple[str, str, str]:
    try:
        return os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_PATH"]
    except KeyError as missing:
        raise SystemExit(f"::error::{missing.args[0]} is not set")


def api_request(
    method: str,
    path: str,
    token: str,
    *,
    query: dict | None = None,
    body: dict | None = None,
) -> dict | None:
    """JSON request to App Store Connect. Returns parsed JSON, or None for 204."""
    url = f"{API}{path}"
    if query:
        url = f"{url}?{urllib.parse.urlencode(query)}"
    data = None
    headers = {
        "Authorization": "Bearer " + token,
        "Accept": "application/json",
    }
    if body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    request = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=120) as reply:
            raw = reply.read()
            if not raw:
                return None
            return json.loads(raw)
    except urllib.error.HTTPError as error:
        detail = error.read().decode("utf-8", errors="replace")
        if error.code == 401:
            raise SystemExit(
                "::error::App Store Connect did not accept the API key (401). "
                "Check that ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8 all belong "
                "to the same key, and that the key has not been revoked."
            )
        if error.code == 403:
            raise SystemExit(
                "::error::The API key is not allowed to do that (403). "
                "It needs the Admin role."
            )
        raise SystemExit(
            f"::error::App Store Connect answered {error.code} for "
            f"{method} {path}: {detail}"
        )
    except urllib.error.URLError as error:
        raise SystemExit(f"::error::App Store Connect could not be reached: {error.reason}")
