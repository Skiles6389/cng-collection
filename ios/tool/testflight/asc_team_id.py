#!/usr/bin/env python3
"""Prints the Apple team id for the bundle id, creating the App ID if needed.

    python3 asc_team_id.py <bundle id> [display name]

Environment: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH.
"""
from __future__ import annotations

import sys

from asc_auth import api_request, env_credentials, make_token


def find_bundle(token: str, bundle_id: str) -> tuple[str, str] | None:
    response = api_request(
        "GET",
        "/bundleIds",
        token,
        query={
            "filter[identifier]": bundle_id,
            "fields[bundleIds]": "identifier,seedId,platform,name",
            "limit": "200",
        },
    )
    for item in (response or {}).get("data") or []:
        attrs = item.get("attributes") or {}
        if attrs.get("identifier") == bundle_id:
            return item["id"], attrs.get("seedId") or ""
    return None


def create_bundle(token: str, bundle_id: str, name: str) -> tuple[str, str]:
    """Register a new iOS App ID. Returns (resource id, seedId / team id)."""
    created = api_request(
        "POST",
        "/bundleIds",
        token,
        body={
            "data": {
                "type": "bundleIds",
                "attributes": {
                    "identifier": bundle_id,
                    "name": name,
                    "platform": "IOS",
                },
            }
        },
    )
    if not created or not created.get("data"):
        raise SystemExit(
            f"::error::App Store Connect did not create the bundle id {bundle_id}."
        )
    item = created["data"]
    seed = (item.get("attributes") or {}).get("seedId") or ""
    if not seed:
        raise SystemExit(
            "::error::Created the bundle id but Apple returned no team (seedId)."
        )
    print(f"Registered bundle id {bundle_id} (team {seed})", file=sys.stderr)
    return item["id"], seed


def ensure_bundle(token: str, bundle_id: str, name: str) -> tuple[str, str]:
    found = find_bundle(token, bundle_id)
    if found:
        return found
    return create_bundle(token, bundle_id, name)


def main():
    if len(sys.argv) not in (2, 3):
        raise SystemExit(__doc__)
    bundle_id = sys.argv[1]
    name = sys.argv[2] if len(sys.argv) == 3 else "Solitaire"
    key_id, issuer_id, key_path = env_credentials()
    token = make_token(key_id, issuer_id, key_path)
    _resource_id, team = ensure_bundle(token, bundle_id, name)
    if not team:
        raise SystemExit(
            f"::error::No team id (seedId) for bundle id {bundle_id}."
        )
    print(team)


if __name__ == "__main__":
    main()
