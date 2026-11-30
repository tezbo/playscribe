#!/usr/bin/env python3
"""Revoke the one Development certificate this CI job created (cap kept since Terry's approval, 2026-11-06).

Automatic signing on a fresh CI runner creates a new "Apple Development: Created via API" certificate on every build
(the key dies with the runner), and the account stops at about a dozen. Run after the build, this revokes that job's
own certificate only. `prune_certs.py snapshot FILE` runs before the build and saves the ids of the Development
certificates that already exist; `prune_certs.py prune FILE` runs after it and revokes the one Development certificate
that is new since that snapshot. bug-086 (30 Nov): the old way guessed the creation time as expiry minus 365 days and
compared it with the job's start (CERT_SINCE); it matched nothing on every release ("0 Development certificate(s) made
during this job"), so every build's certificate stayed and beta 7 hit Apple's cap. A list diff needs no dates. A Mac's or a person's certificate, even one also "Created via API", and
every Distribution certificate are never touched. Until 22 Nov this revoked the oldest CI-looking certificates, which
revoked one made 3 minutes before the 18 Nov release build started (likely a Mac's) and probably sent Terry Apple's "has revoked your certificate" email.
If no certificate or more than one is new, it revokes nothing. Prints ids, types and dates only, never a certificate's
name (a person's certificate carries their name). Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8 or ASC_KEY_P8_BASE64,
plus pyjwt, cryptography and requests.
"""
import base64, os, re, sys, time
import jwt, requests

API = "https://api.appstoreconnect.apple.com/v1/certificates"


def pem():
    raw = os.environ.get("ASC_KEY_P8") or base64.b64decode(os.environ["ASC_KEY_P8_BASE64"]).decode()
    body = re.sub(r"\\n|[^A-Za-z0-9+/=]", "", re.sub(r"-----[A-Z ]+-----", "", raw))
    i = body.find("MIG")
    if i >= 0:
        n = base64.b64decode(body[i:i + 4])[2] + 3
        body = body[i:i + (n + 2) // 3 * 4]
    lines = "\n".join(body[k:k + 64] for k in range(0, len(body), 64))
    return "-----BEGIN PRIVATE KEY-----\n" + lines + "\n-----END PRIVATE KEY-----\n"


def headers():
    now = int(time.time())
    tok = jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
                     pem(), algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"]})
    return {"Authorization": "Bearer " + tok}


def is_development(c):
    """Any development-signing type (DEVELOPMENT, IOS_DEVELOPMENT, MAC_APP_DEVELOPMENT); never a distribution one."""
    t = c["attributes"].get("certificateType") or ""
    return "DEVELOPMENT" in t and "DISTRIBUTION" not in t


def development(h):
    r = requests.get(API + "?limit=200", headers=h)
    r.raise_for_status()
    return [c for c in r.json()["data"] if is_development(c)]


def new_since(before_ids, after):
    """The certificates in `after` whose ids were not in the snapshot."""
    return [c for c in after if c["id"] not in before_ids]


def choose(before_ids, after):
    """The one certificate this job made, or None, with the reason. Revokes only a single new certificate that is also
    "Created via API": if CI signing failed before making its own and a person made one in Xcode meanwhile, that one is
    new too, and revoking it was the 18/22 Nov mistake (Quinn, #707)."""
    mine = new_since(before_ids, after)
    if len(mine) != 1:
        return None, f"{len(mine)} new: not exactly one, revoking nothing"
    if mine[0]["attributes"].get("displayName") != "Created via API":
        return None, "the one new certificate was not created via the API, revoking nothing"
    return mine[0], "one new certificate, created via the API"


def describe(c):
    a = c["attributes"]
    return f'{c["id"]} {a.get("certificateType")} expires {a.get("expirationDate")} api={a.get("displayName") == "Created via API"}'


def main(argv):
    if len(argv) != 3 or argv[1] not in ("snapshot", "prune"):
        print("usage: prune_certs.py snapshot|prune FILE")
        return 2
    mode, path = argv[1], argv[2]
    h = headers()
    certs = development(h)
    print(f"{len(certs)} Development certificate(s) on the account")
    if mode == "snapshot":
        with open(path, "w") as f:
            f.write("\n".join(c["id"] for c in certs) + "\n")
        return 0
    try:
        with open(path) as f:
            before = {line.strip() for line in f if line.strip()}
    except FileNotFoundError:
        print("no snapshot from before the build: revoking nothing")
        return 0
    mine = new_since(before, certs)
    print(f"{len(mine)} Development certificate(s) made during this job")
    for c in mine:
        print("  new:", describe(c))
    c, why = choose(before, certs)
    print(why)
    if c is None:
        return 0
    d = requests.delete(f"{API}/{c['id']}", headers=h)
    print("revoke", describe(c), d.status_code)
    d.raise_for_status()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
