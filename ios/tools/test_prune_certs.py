"""Offline tests of prune_certs' choice (bug-086, Quinn's conditions on #707). Run: python3 ios/tools/test_prune_certs.py"""
import os, sys, types, unittest

for m in ("jwt", "requests"):   # the choice needs neither; the real run installs them
    sys.modules.setdefault(m, types.ModuleType(m))
sys.path.insert(0, os.path.dirname(__file__))
import prune_certs as p


def cert(i, kind="DEVELOPMENT", name="Created via API"):
    return {"id": i, "attributes": {"certificateType": kind, "displayName": name, "expirationDate": "2027-11-30T00:00:00Z"}}


class Choose(unittest.TestCase):
    before = {"OLD1", "OLD2"}

    def test_one_new_api_certificate_is_revoked(self):
        c, _ = p.choose(self.before, [cert("OLD1"), cert("OLD2"), cert("NEW")])
        self.assertEqual(c["id"], "NEW")

    def test_two_new_revokes_nothing(self):
        c, why = p.choose(self.before, [cert("OLD1"), cert("NEW1"), cert("NEW2")])
        self.assertIsNone(c)
        self.assertIn("2 new", why)

    def test_none_new_revokes_nothing(self):
        c, why = p.choose(self.before, [cert("OLD1"), cert("OLD2")])
        self.assertIsNone(c)
        self.assertIn("0 new", why)

    def test_one_new_made_by_a_person_is_kept(self):
        c, why = p.choose(self.before, [cert("OLD1"), cert("XCODE", name="A person's Mac")])
        self.assertIsNone(c)
        self.assertIn("not created via the API", why)

    def test_distribution_certificates_are_never_listed(self):
        self.assertEqual([c["id"] for c in [cert("D", "DISTRIBUTION"), cert("I", "IOS_DISTRIBUTION"), cert("A")] if p.is_development(c)], ["A"])


if __name__ == "__main__":
    unittest.main()
