import unittest
from matching import AddressMatch
from validation import VerifiedLink, approve_candidates


class ValidationTests(unittest.TestCase):
    def setUp(self):
        self.candidates = [
            AddressMatch("voie", "50001", "road", "a", 0.0),
            AddressMatch("voie", "50001", "road", "b", 0.0),
        ]

    def test_no_evidence_means_no_approval(self):
        self.assertEqual(approve_candidates(self.candidates, []), [])

    def test_two_verified_addresses_can_seed_matching(self):
        verified = [
            VerifiedLink("a", "road", "voie", "50001", "verified access"),
            VerifiedLink("b", "road", "voie", "50001", "verified access"),
        ]
        result = approve_candidates(self.candidates, verified)
        self.assertEqual(len(result), 2)
        self.assertTrue(all(item.confidence == 1.0 for item in result))

    def test_wrong_road_does_not_approve(self):
        verified = [VerifiedLink("a", "other", "voie", "50001", "reviewed")]
        self.assertEqual(approve_candidates(self.candidates, verified), [])

    def test_conflicting_evidence_rejects_address(self):
        verified = [
            VerifiedLink("a", "road", "voie", "50001", "reviewed"),
            VerifiedLink("a", "other", "voie", "50001", "reviewed"),
        ]
        self.assertEqual(approve_candidates(self.candidates, verified), [])

    def test_blank_evidence_not_accepted(self):
        verified = [VerifiedLink("a", "road", "voie", "50001", " ")]
        self.assertEqual(approve_candidates(self.candidates, verified), [])


if __name__ == "__main__":
    unittest.main()
