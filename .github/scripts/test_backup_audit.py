"""Offline tests of the backup audit rules: python3 -m unittest discover -s .github/scripts"""
import unittest

from backup_audit import DAY, HIDDEN_TO_DELETE_DAYS, VISIBLE_DAYS, Version, audit_bucket

NOW = 1_800_000_000.0
RULES = [{"fileNamePrefix": p, "daysFromUploadingToHiding": d, "daysFromHidingToDeleting": HIDDEN_TO_DELETE_DAYS}
         for p, d in VISIBLE_DAYS.items()]
BASE = "pitr/7719/basebackups_005/base_000000010000000000000008_backup_stop_sentinel.json"
DUMP = "ltr/7719/2026-12-13T130642Z.dump.lz4"
WAL = "pitr/7719/wal_005/000000010000000000000009.lz4"


def up(name, age_s, size=100):
    return Version(name, "upload", NOW - age_s, size)


def hide(name, age_s):
    return Version(name, "hide", NOW - age_s, 0)


HEALTHY = [up(BASE, 3600), up(DUMP, 2 * DAY), up(WAL, 600)]


class AuditRules(unittest.TestCase):
    def problems(self, versions, rules=RULES):
        return audit_bucket(rules, versions, NOW)[0]

    def test_healthy_bucket(self):
        self.assertEqual(self.problems(HEALTHY), [])

    def test_lifecycle_hide_is_fine(self):
        old = "pitr/7719/wal_005/000000010000000000000001.lz4"
        self.assertEqual(self.problems(HEALTHY + [up(old, 17 * DAY), hide(old, 1 * DAY)]), [])

    def test_early_hide_is_reported(self):
        p = self.problems(HEALTHY + [hide(WAL, 60)])
        self.assertTrue(any("hidden after" in x for x in p), p)

    def test_hidden_newest_base_counts_as_missing(self):
        p = self.problems([up(BASE, 3600), hide(BASE, 60), up(DUMP, DAY)])
        self.assertTrue(any("hidden after" in x for x in p) and any("no base" in x for x in p), p)

    def test_overwrite_with_other_content(self):
        p = self.problems(HEALTHY + [up(WAL, 60, size=7)])
        self.assertTrue(any("overwritten" in x for x in p), p)

    def test_reupload_of_the_same_size_is_fine(self):
        self.assertEqual(self.problems(HEALTHY + [up(WAL, 60)]), [])

    def test_old_base_and_dump(self):
        p = self.problems([up(BASE, 27 * 3600), up(DUMP, 9 * DAY)])
        self.assertEqual(len([x for x in p if "old" in x]), 2, p)

    def test_empty_bucket(self):
        p = self.problems([])
        self.assertIn("no base backup", p)
        self.assertIn("no dump backup", p)

    def test_changed_rules(self):
        p = self.problems(HEALTHY, rules=RULES[:1])
        self.assertTrue(any("lifecycle rules changed" in x for x in p), p)

    def test_file_outside_known_prefixes(self):
        p = self.problems(HEALTHY + [up("t018/probe.txt", 60)])
        self.assertTrue(any("outside" in x for x in p), p)

    def test_names_are_cleaned(self):
        p = self.problems(HEALTHY + [up("x/\x1b[31mevil", 60)])
        self.assertTrue(all("\x1b" not in x for x in p), p)


if __name__ == "__main__":
    unittest.main()
