import csv
import json
import tempfile
import unittest
from pathlib import Path

from finish_detail_import import verify_complete


class CompletionGateTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.source = self.root / "list.csv"
        self.details = self.root / "details.csv"
        self.state = self.root / "state.json"
        self.write(self.source, [{"detail_url": "a"}, {"detail_url": "b"}])
        self.state.write_text(json.dumps({"failures": {}}), encoding="utf-8")

    def write(self, path, rows):
        with path.open("w", encoding="utf-8", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=rows[0].keys())
            writer.writeheader()
            writer.writerows(rows)

    def test_partial_or_substituted_urls_are_rejected(self):
        for urls in [["a"], ["a", "c"], ["a", "a"]]:
            self.write(self.details, [{"medicine_url": u, "medicine_name": "Medicine"} for u in urls])
            with self.assertRaises(ValueError):
                verify_complete(self.source, self.details, self.state)

    def test_complete_urls_pass(self):
        self.write(self.details, [{"medicine_url": u, "medicine_name": "Medicine"} for u in ["a", "b"]])
        self.assertEqual(verify_complete(self.source, self.details, self.state), 2)

    def test_unresolved_failures_are_rejected(self):
        self.write(self.details, [{"medicine_url": u, "medicine_name": "Medicine"} for u in ["a", "b"]])
        self.state.write_text(json.dumps({"failures": {"a": {"attempts": 1}}}), encoding="utf-8")
        with self.assertRaises(ValueError):
            verify_complete(self.source, self.details, self.state)


if __name__ == "__main__":
    unittest.main()
