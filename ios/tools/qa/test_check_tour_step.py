"""Offline tests of check_tour_step (s-tour-b-07). Run: python3 ios/tools/qa/test_check_tour_step.py"""
import os, sys, tempfile, unittest

sys.path.insert(0, os.path.dirname(__file__))
import check_tour_step as c

HEAD = "App: Playscribe  669x835  (inner display)\n\n"
ADD = '  @1  Button  "Add 2 games"  #tourPickAdd  (40,700 200x44)\n'
SKIP = '  @2  Button  "Skip tour"  #tourPickSkipTour  (40,760 200x44)\n'
REQ = ["tourPickAdd", "tourPickSkipTour"]


def run(body, pose, req=REQ):
    with tempfile.NamedTemporaryFile("w", suffix="-ui.txt", delete=False) as f:
        f.write(HEAD + body)
    try:
        return c.check(f.name, "pick", pose, req)
    finally:
        os.unlink(f.name)


class Check(unittest.TestCase):
    def test_step_whole_passes(self):
        self.assertEqual(run(ADD + SKIP, "tabletop"), [])

    def test_missing_control_fails_by_name(self):
        self.assertEqual(len(run(ADD, "other")), 1)
        self.assertIn("tourPickSkipTour", run(ADD, "other")[0])

    def test_tappable_above_the_tabletop_fold_fails(self):
        bad = '  @3  Button  "Skip"  #tourPickSkip  (40,300 200x44)\n'
        self.assertEqual(len(run(ADD + SKIP + bad, "tabletop")), 1)
        self.assertEqual(run(ADD + SKIP + bad, "other"), [])

    def test_tappable_across_the_book_hinge_fails(self):
        bad = '  @3  Button  "Skip"  #tourPickSkip  (440,300 80x44)\n'
        self.assertEqual(len(run(ADD + SKIP + bad, "book")), 1)

    def test_nested_node_numbers_are_read(self):
        # run 51810501416: rows such as "@7 #1@2  Button" (a control inside a numbered group) were skipped, so a present id read as missing
        row = '  @7 #1@2  Button  "Turn on the outer cover"  #outerNoticeTurnOn  (16,651 581x58)\n'
        self.assertEqual(run(row, "tabletop", ["outerNoticeTurnOn"]), [])

    def test_text_above_the_fold_is_fine(self):
        text = '  @3  StaticText  "Pick your games"  (40,100 300x30)\n'
        self.assertEqual(run(ADD + SKIP + text, "tabletop"), [])


    def test_warning_must_sit_above_the_button(self):
        line = '  @4  StaticText  "Camera"  #outerNoticeLine1  (40,%d 300x40)\n'
        btn = '  @5  Button  "Turn on"  #outerNoticeTurnOn  (40,400 300x44)\n'
        order = ["outerNoticeLine1<outerNoticeTurnOn"]
        self.assertEqual(run(line % 100 + btn, "other", order), [])
        self.assertEqual(len(run(line % 500 + btn, "other", order)), 1)
        self.assertEqual(len(run(btn, "other", order)), 1)

    def test_within_requires_the_whole_frame_on_screen(self):
        btn = '  @5  Button  "Not now"  #poseTipButton  (40,845 200x44)\n'
        os.environ["TOUR_WITHIN"] = "1"
        try:
            self.assertEqual(len(run(btn, "other", ["poseTipButton"])), 1)  # y 845 + 44 on a 835 pt screen
        finally:
            del os.environ["TOUR_WITHIN"]
        self.assertEqual(run(btn, "other", ["poseTipButton"]), [])


if __name__ == "__main__":
    unittest.main()
