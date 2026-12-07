import json, os, sys, tempfile, unittest
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from card_check import check
from groom import load


def cards(**kw):
    d = tempfile.mkdtemp()
    for cid, c in kw.items():
        json.dump(c, open(os.path.join(d, cid.replace('_', '-') + '.json'), 'w'))
    return list(load(d))


class CardCheck(unittest.TestCase):
    def setUp(self):
        self.c = cards(
            good_card={'est_work': '1.5 h'},
            minutes_card={'est_work': 'about 45 min'},
            ne_reason={'est_work': 'n/e: no comparable cards', 'basis': 'x'},
            ne_bare={'est_work': 'n/e'},
            ne_placeholder={'est_work': 'n/e until estimate.py is run', 'basis': 'none yet.'},
            empty_card={},
        )

    def test_pass(self):
        self.assertEqual(check('Fixes it.\n\nCard: good-card\n', self.c), [])
        self.assertEqual(check('Card: `minutes-card`', self.c), [])
        self.assertEqual(check('Card: ne-reason', self.c), [])

    def test_id_anywhere(self):
        self.assertEqual(check('Part of good-card, see board.', self.c), [])

    def test_no_card(self):
        r = check('No link here.', self.c)
        self.assertEqual(len(r), 1)
        self.assertTrue(r[0].startswith('FAIL no-card:'))

    def test_unknown_card(self):
        self.assertTrue(check('Card: made-up-card', self.c)[0].startswith('FAIL no-card:'))

    def test_no_estimate(self):
        for cid in ('empty-card', 'ne-bare', 'ne-placeholder'):
            r = check(f'Card: {cid}', self.c)
            self.assertEqual(len(r), 1, cid)
            self.assertTrue(r[0].startswith('FAIL no-estimate:'), cid)

    def test_l0_exempt_only_when_asked(self):
        self.assertEqual(check('Lane: L0\nDocs only', self.c, True), [])
        self.assertTrue(check('Lane: L0\nDocs only', self.c, False)[0].startswith('FAIL no-card:'))


if __name__ == '__main__':
    unittest.main()
