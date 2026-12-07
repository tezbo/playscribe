import os, sys, unittest
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from body_check import check


class BodyCheck(unittest.TestCase):
    def test_pass(self):
        self.assertEqual(check('Does a thing.\n\nCard: oia-0207-12-no-card-no-merge\nEstimate: 0.7 h\n'), [])
        self.assertEqual(check('Card: `feed-health-weekly-summary`\nEstimate: about 45 min'), [])
        self.assertEqual(check('Card: bug-107\nEstimate: n/e: no comparable cards yet'), [])

    def test_missing_card_names_the_card_line(self):
        r = check('Estimate: 1 h')
        self.assertEqual(len(r), 1)
        self.assertTrue(r[0].startswith('FAIL card-line:'))

    def test_missing_estimate_names_the_estimate_line(self):
        r = check('Card: bug-107')
        self.assertEqual(len(r), 1)
        self.assertTrue(r[0].startswith('FAIL estimate-line:'))

    def test_both_missing_reports_both(self):
        self.assertEqual([x.split(':')[0] for x in check('Nothing here')], ['FAIL card-line', 'FAIL estimate-line'])

    def test_bad_values(self):
        for body in ('Card: <card id>\nEstimate: 1 h', 'Card: nodash\nEstimate: 1 h', 'Card: bug-107\nEstimate: soon',
                     'Card: bug-107\nEstimate: n/e', 'Card: bug-107\nEstimate: <number> h', 'Card: bug-107\nEstimate:'):
            self.assertTrue(check(body), body)

    def test_l0_exempt_only_when_asked(self):
        self.assertEqual(check('Lane: L0\nDocs only', True), [])
        self.assertEqual(len(check('Lane: L0\nDocs only', False)), 2)


if __name__ == '__main__':
    unittest.main()
