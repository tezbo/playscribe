import unittest
from duo_multi import artifact_name, parse_apps, plan

XC = "45e3490f"


class Parse(unittest.TestCase):
    def test_items_and_default_routes(self):
        self.assertEqual(parse_apps("claude/a:library/playing,gamepage/dawnwalker;29a6cc89\n53d7565a: add/picked"),
                         [{"ref": "claude/a", "routes": ["library/playing", "gamepage/dawnwalker"]},
                          {"ref": "29a6cc89", "routes": ["library/playing"]},
                          {"ref": "53d7565a", "routes": ["add/picked"]}])

    def test_empty(self):
        self.assertEqual(parse_apps(""), [])
        self.assertEqual(parse_apps(" ; \n"), [])


class Plan(unittest.TestCase):
    resolve = staticmethod(lambda ref: {"a": ("a" * 40, "t" * 40), "b": ("b" * 40, "u" * 40)}.get(ref))

    def test_key_is_the_ios_tree_and_xcode(self):
        self.assertEqual(artifact_name("abc", XC), "ios-build-abc-45e3490f")
        p = plan([{"ref": "a", "routes": ["r"]}], self.resolve, lambda n: "99" if n == "ios-build-" + "t" * 40 + "-" + XC else None, XC)
        self.assertEqual(p[0]["status"], "run")
        self.assertEqual(p[0]["run_id"], "99")
        self.assertEqual(p[0]["sha7"], "aaaaaaa")

    def test_no_artifact_is_skipped_never_built(self):
        p = plan([{"ref": "b", "routes": ["r"]}], self.resolve, lambda n: None, XC)
        self.assertEqual(p[0]["status"], "skip")
        self.assertIn("no Precheck PASS products", p[0]["reason"])

    def test_artifact_of_another_tree_is_not_used(self):
        # the lookup is by this tree's name only: an artifact for tree "t" does not serve branch "b" (tree "u")
        have = {"ios-build-" + "t" * 40 + "-" + XC: "5"}
        p = plan([{"ref": "a", "routes": ["r"]}, {"ref": "b", "routes": ["r"]}], self.resolve, have.get, XC)
        self.assertEqual([x["status"] for x in p], ["run", "skip"])

    def test_unfetchable_ref_is_skipped(self):
        p = plan([{"ref": "nope", "routes": ["r"]}], self.resolve, lambda n: "1", XC)
        self.assertEqual(p[0]["status"], "skip")
        self.assertIn("fetched", p[0]["reason"])

    def test_xcode_change_is_a_miss(self):
        have = {"ios-build-" + "t" * 40 + "-oldxcode0": "5"}
        p = plan([{"ref": "a", "routes": ["r"]}], self.resolve, have.get, XC)
        self.assertEqual(p[0]["status"], "skip")


if __name__ == "__main__":
    unittest.main()
