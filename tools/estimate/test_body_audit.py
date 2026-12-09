import unittest
from body_audit import audit_row

CARDS = {'a-1': {'est_work': '1.2 h (O 0.5)'}, 'b-2': {'est_work': 'n/e: admin item'}, 'c-3': {'est_work': '2 h'}}
pr = lambda body: {'number': 7, 'body': body}


class Audit(unittest.TestCase):
    def test_match_same_hours(self):
        self.assertEqual(audit_row(pr('Card: a-1\nEstimate: 1.2 h'), CARDS)[4], 'match')

    def test_mismatch_hours(self):
        self.assertEqual(audit_row(pr('Card: c-3\nEstimate: 0.5 h'), CARDS)[4], 'mismatch')

    def test_both_not_estimated_match(self):
        self.assertEqual(audit_row(pr('Card: b-2\nEstimate: n/e: no comparable'), CARDS)[4], 'match')

    def test_number_against_ne_mismatch(self):
        self.assertEqual(audit_row(pr('Card: b-2\nEstimate: 1 h'), CARDS)[4], 'mismatch')

    def test_missing_lines(self):
        self.assertEqual(audit_row(pr('just text'), CARDS)[4], 'missing')
        self.assertEqual(audit_row(pr('Card: a-1'), CARDS)[4], 'missing')

    def test_card_not_on_board_and_l0(self):
        self.assertEqual(audit_row(pr('Card: z-9\nEstimate: 1 h'), CARDS)[4], 'card-not-on-board')
        self.assertEqual(audit_row(pr('Lane: L0\nDocs'), CARDS)[4], 'l0-exempt')


if __name__ == '__main__':
    unittest.main()
