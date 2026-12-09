"""Checks that every skill directory can be copied on its own with its license."""

from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[1]


def skills(root=ROOT):
    return sorted(p.parent for p in root.glob('*/SKILL.md'))


def frontmatter(skill_md):
    match = re.match(r'---\n(.*?)\n---\n', skill_md.read_text(), re.S)
    return match.group(1) if match else ''


class Layout(unittest.TestCase):
    def test_every_skill_carries_the_repository_license(self):
        license_text = (ROOT / 'LICENSE').read_text()
        self.assertTrue(skills())
        for skill in skills():
            with self.subTest(skill=skill.name):
                self.assertEqual((skill / 'LICENSE.txt').read_text(), license_text)
                self.assertRegex(frontmatter(skill / 'SKILL.md'), r'(?m)^license: MIT$')

    def test_skill_name_matches_its_directory(self):
        for skill in skills():
            with self.subTest(skill=skill.name):
                self.assertRegex(frontmatter(skill / 'SKILL.md'), rf'(?m)^name: {re.escape(skill.name)}$')


if __name__ == '__main__':
    unittest.main()
