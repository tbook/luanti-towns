"""Unit tests for the pure parts of tools/workshop_export/export.py (#538).

Run from the repo root:  python3 -m unittest tools/test_export.py
"""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent / 'workshop_export'))
import export  # noqa: E402


class WorldNameTests(unittest.TestCase):
    def test_folder_name_is_unchanged(self):
        self.assertEqual(export.world_name('TownsWorkshop'), 'TownsWorkshop')

    def test_absolute_path_reduces_to_final_component(self):
        self.assertEqual(export.world_name('/Users/someone/minetest/worlds/TownsWorkshop'), 'TownsWorkshop')

    def test_trailing_slash_is_ignored(self):
        self.assertEqual(export.world_name('/Users/someone/worlds/TownsWorkshop/'), 'TownsWorkshop')


if __name__ == '__main__':
    unittest.main()
