"""A tester's words, device and screenshots never reach the public issue, and only the asker can read them (t-081)."""
import io
import json
import os
import sys
import unittest
import zipfile

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa

sys.path.insert(0, os.path.dirname(__file__))
import asc_feedback as fb  # noqa: E402
import asc_feedback_item as one  # noqa: E402

PRIVATE = {"comment": "My library shows Stardew Valley", "deviceModel": "iPhone99_1", "osVersion": "27.9.9", "locale": "qq-QQ",
           "timeZone": "Moon/Base", "createdDate": "2031-02-03T04:05:06Z", "email": "tester@example.com", "deviceFamily": "IPHONEX",
           "screenshots": [{"url": "https://example.com/shot-secret"}]}
ITEM = {"id": "abc-123", "attributes": PRIVATE}


class PublicIssue(unittest.TestCase):
    def test_no_tester_value_in_the_issue(self):
        for path, title in fb.KINDS:
            text = json.dumps(fb.issue_for(path, title, ITEM, "33"))
            for value in [v for v in PRIVATE.values() if isinstance(v, str)] + ["shot-secret"]:
                self.assertNotIn(value, text)
            self.assertIn("build 33", text)
            self.assertIn("<!-- asc-feedback:abc-123 -->", text)  # the marker that stops a second issue

    def test_an_unknown_build(self):
        self.assertIn("unknown build", fb.issue_for(*fb.KINDS[0], ITEM, None)["title"])


class PrivateRoute(unittest.TestCase):
    def setUp(self):
        self.mine = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        self.pub = self.mine.public_key().public_bytes(serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo).decode()

    def test_only_the_asker_reads_it(self):
        data, shots, missing = one.bundle(ITEM, lambda url: b"\xff\xd8jpeg")
        self.assertEqual((shots, missing), (1, 0))
        enc, key = one.seal(data, self.pub)
        self.assertNotIn(b"Stardew", enc)
        z = zipfile.ZipFile(io.BytesIO(one.unseal(enc, key, self.mine)))
        info = json.loads(z.read("feedback.json"))
        self.assertEqual((info["comment"], info["deviceModel"]), (PRIVATE["comment"], PRIVATE["deviceModel"]))
        self.assertNotIn("email", info)
        self.assertEqual(z.read("screenshot-1.jpg"), b"\xff\xd8jpeg")
        other = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        with self.assertRaises(ValueError):
            one.unseal(enc, key, other)

    def test_a_screenshot_that_will_not_load_is_counted(self):
        self.assertEqual(one.bundle(ITEM, lambda url: None)[1:], (0, 1))


if __name__ == "__main__":
    unittest.main()
