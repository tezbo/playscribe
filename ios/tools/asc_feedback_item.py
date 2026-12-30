"""Fetch one TestFlight feedback item and write it encrypted, for the teammate who asked (never printed, never in the repo).

Usage (workflow_dispatch of testflight-feedback.yml with feedback_id, feedback_kind and feedback_pubkey; docs/testflight-feedback.md):
reads the screenshot or crash submission, puts the comment, device, OS version, locale, date and screenshots in one zip, encrypts it
with a fresh Fernet key, wraps that key with the requester's RSA public key (OAEP SHA-256) and writes feedback.enc + feedback.key for
upload as an artifact. Only the requester's private key opens it. Logs show sizes and counts only.
"""
import base64
import io
import json
import os
import sys
import zipfile

import requests
from cryptography.fernet import Fernet
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding

sys.path.insert(0, os.path.dirname(__file__))
from asc_feedback import ASC, asc_session  # noqa: E402

PATHS = {"screenshot": "betaFeedbackScreenshotSubmissions", "crash": "betaFeedbackCrashSubmissions"}
# What a reader needs. The tester's email is left out on purpose: nobody has to see it to act on feedback.
FIELDS = ("comment", "createdDate", "deviceModel", "deviceFamily", "osVersion", "locale", "timeZone", "appPlatform")
OAEP = padding.OAEP(mgf=padding.MGF1(hashes.SHA256()), algorithm=hashes.SHA256(), label=None)


def bundle(item, get):
    """One zip: feedback.json and the screenshots. `get(url)` returns the bytes of a screenshot, or None."""
    a = item.get("attributes") or {}
    shots, missing = [], 0
    for shot in a.get("screenshots") or []:
        raw = get(shot.get("url")) if shot.get("url") else None
        if raw:
            shots.append(raw)
        else:
            missing += 1
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        info = {"id": item.get("id"), **{k: a[k] for k in FIELDS if k in a}, "screenshots": len(shots), "screenshotsMissing": missing}
        z.writestr("feedback.json", json.dumps(info, indent=1, ensure_ascii=False))
        for n, raw in enumerate(shots, 1):
            z.writestr(f"screenshot-{n}.{'png' if raw[:4] == bytes([0x89]) + b'PNG' else 'jpg'}", raw)
    return out.getvalue(), len(shots), missing


def seal(data, pub):
    key = Fernet.generate_key()
    wrapped = serialization.load_pem_public_key(pub.encode()).encrypt(key, OAEP)
    return Fernet(key).encrypt(data), base64.b64encode(wrapped)


def unseal(enc, wrapped, private_key):
    return Fernet(private_key.decrypt(base64.b64decode(wrapped), OAEP)).decrypt(enc)


def fetch_shot(url):
    # Signed links on Apple's own storage: fetched without our key. A failure is counted, never printed (the error text holds the link).
    try:
        r = requests.get(url, timeout=60)
        return r.content if r.status_code == 200 else None
    except requests.RequestException:
        return None


def main():
    fid, kind, pub = (os.environ.get(k, "").strip() for k in ("FEEDBACK_ID", "FEEDBACK_KIND", "FEEDBACK_PUBKEY"))
    if not fid or not pub or kind not in PATHS:
        print("::error::FEEDBACK_ID, FEEDBACK_PUBKEY and FEEDBACK_KIND (screenshot or crash) are required")
        return 1
    if not all(c.isalnum() or c in "-_" for c in fid):
        print("::error::FEEDBACK_ID may hold only letters, digits, - and _")
        return 1
    try:
        r = asc_session().get(f"{ASC}/v1/{PATHS[kind]}/{fid}", timeout=60)
    except requests.RequestException as e:
        print(f"::error::feedback item not read: {type(e).__name__}")
        return 1
    print(f"feedback item status {r.status_code}")
    if r.status_code != 200:
        return 1
    data, shots, missing = bundle(r.json().get("data") or {}, fetch_shot)
    enc, wrapped = seal(data, pub)
    with open("feedback.enc", "wb") as f:
        f.write(enc)
    with open("feedback.key", "wb") as f:
        f.write(wrapped)
    print(f"sealed {len(data)} bytes, {shots} screenshot(s), {missing} missing")
    return 0


def open_files(private_pem, folder="."):
    with open(private_pem, "rb") as f:
        key = serialization.load_pem_private_key(f.read(), password=None)
    with open(os.path.join(folder, "feedback.enc"), "rb") as f, open(os.path.join(folder, "feedback.key"), "rb") as g:
        data = unseal(f.read(), g.read(), key)
    with open(os.path.join(folder, "feedback.zip"), "wb") as f:
        f.write(data)
    print("wrote feedback.zip")
    return 0


if __name__ == "__main__":
    sys.exit(open_files(*sys.argv[2:]) if sys.argv[1:2] == ["open"] else main())
