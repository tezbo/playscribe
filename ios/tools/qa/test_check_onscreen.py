"""Offline tests of check_onscreen (bug-095, card qa-onscreen-scroll-rows). Run: python3 ios/tools/qa/test_check_onscreen.py"""
import os, sys, tempfile, unittest

sys.path.insert(0, os.path.dirname(__file__))
import check_onscreen as c

HEAD = "App: Playscribe  669x951  (inner display)\n\n[Content  y=120..831]\n"
STRIP = "".join(f'  @{i}  Button  "Titles starting with {l}"  #letter-{l}  ({16 + 128 * i},723 124x124)\n'
                for i, l in enumerate("ABCDEF"))   # F at x=656, w=124: past 669


def run(body):
    with tempfile.NamedTemporaryFile("w", suffix="-ui.txt", delete=False) as f:
        f.write(HEAD + body)
    try:
        return c.check(f.name)
    finally:
        os.unlink(f.name)


class Check(unittest.TestCase):
    def test_scroll_row_child_past_the_edge_passes(self):
        # run 47784908019 on 3909126: the Tabletop letter strip at AX5, F under the edge fade
        self.assertEqual(run(STRIP), [])

    def test_fixed_chip_past_the_edge_still_fails(self):
        bad = run('  @1  Button  "New update"  (600,200 120x44)\n')
        self.assertEqual(len(bad), 1)
        self.assertIn("New update", bad[0])

    def test_fixed_chip_with_an_id_past_the_edge_still_fails(self):
        self.assertEqual(len(run('  @1  Button  "Genre"  #chip-genre  (-20,200 120x44)\n')), 1)

    def test_scroll_row_with_no_child_on_screen_fails(self):
        # a listed row whose every child is off screen is not a visible scroll row: report it
        off = '  @1  Button  "Titles starting with Y"  #letter-Y  (640,723 124x124)\n'
        self.assertEqual(len(run(off)), 1)

    def test_one_rows_children_do_not_excuse_another_row(self):
        body = '  @1  Button  "Titles starting with A"  #letter-A  (16,723 124x124)\n' \
               '  @2  Button  "Some game"  #similarGame  (600,300 140x187)\n'
        self.assertEqual(len(run(body)), 1)

    def test_probes_and_narrow_elements_still_ignored(self):
        self.assertEqual(run('  @1  StaticText  "qa"  #qaProbe  (700,0 3x1)\n'), [])


if __name__ == "__main__":
    unittest.main()
