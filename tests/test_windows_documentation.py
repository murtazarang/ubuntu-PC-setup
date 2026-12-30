"""Check Windows documentation and fresh/migration boundaries."""
from pathlib import Path
import re
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]


class WindowsDocumentationTests(unittest.TestCase):
    def test_repository_paths_do_not_collide_on_windows(self):
        paths = subprocess.check_output(['git', 'ls-files'], cwd=ROOT, text=True).splitlines()
        folded = {}
        for path in paths:
            key = path.casefold()
            self.assertNotIn(key, folded, f'Windows filename collision: {folded.get(key)} / {path}')
            folded[key] = path

    def test_fresh_windows_runs_only_new_text_stack(self):
        setup = (ROOT / 'windows/Setup.ps1').read_text()
        self.assertIn('Install-UnslothAI.ps1', setup)
        for old in ('Hermes', 'Install-Reference.ps1', 'ArchiveDirectory', 'Install-Colibri.ps1',
                    'Install-OpenWebUI.ps1', 'Install-OMP.ps1',
                    'Migrate-ExistingAI.ps1', 'Remove-LegacyAI.ps1'):
            self.assertNotIn(old, setup)

    def test_step_order_and_data_drive_scope(self):
        setup = (ROOT / 'windows/Setup.ps1').read_text()
        scripts = re.findall(r"@\{ Script = '([\w-]+\.ps1)'", setup)
        self.assertEqual(scripts, [
            'Install-Updates.ps1', 'Install-Drivers.ps1', 'Install-Apps.ps1',
            'Initialize-DataDrive.ps1', 'Install-ZeusCast.ps1', 'Configure-Memory.ps1', 'Configure-Desktop.ps1',
            'Configure-Firefox.ps1', 'Configure-Chrome.ps1', 'Install-SignalRgbEffects.ps1',
            'Set-SignalRgbLayout.ps1', 'Install-MiniDisplay.ps1', 'Install-UnslothAI.ps1',
            'Install-InferZero.ps1',
        ])
        for script in scripts:
            self.assertTrue((ROOT / 'windows' / script).is_file(), script)
        # Unattended setup must never erase a hard drive, and only one PC has this step.
        self.assertEqual(setup.count('Initialize-DataDrive.ps1'), 1)
        self.assertRegex(setup, r"(?m)'Initialize-DataDrive\.ps1'.* Arguments = '-NeverErase'; PC = 'NvidiaDual' \}$")
        self.assertRegex(setup, r"(?m)'Install-ZeusCast\.ps1'.* PC = 'Intel' \}$")
        self.assertRegex(setup, r"(?m)'Install-InferZero\.ps1'.* PC = 'Intel'$")
        self.assertRegex(setup, r"(?m)'Install-MiniDisplay\.ps1'.* PC = 'NvidiaSingle' \}$")

    def test_workflow_runs_every_powershell_test(self):
        workflow = (ROOT / '.github/workflows/windows-draft-checks.yml').read_text()
        for test in (ROOT / 'windows/tests').glob('*.ps1'):
            self.assertIn(f'./windows/tests/{test.name}', workflow)

    def test_documented_models_and_shortcut_match_the_installer(self):
        installer = (ROOT / 'windows/Install-UnslothAI.ps1').read_text()
        guide = (ROOT / 'windows/README.md').read_text()
        details = (ROOT / 'docs/unsloth-local-ai.md').read_text()
        quants = dict(re.findall(r"(\w+) = '(UD-\w+)'", installer))
        self.assertEqual(set(quants), {'Intel', 'NvidiaSingle', 'NvidiaDual'})
        self.assertIn("'Local AI (Qwen4).url'", installer)
        for docs in (guide, details):
            self.assertIn('**Local AI (Qwen4)**', docs)
            for hardware, quant in quants.items():
                self.assertRegex(docs, rf'(?m)^\|.*`{hardware}` \|.*`{quant}`')
        self.assertIn('(../docs/unsloth-local-ai.md)', guide)

    def test_migration_documents_separate_path(self):
        guide = (ROOT / 'windows/README.md').read_text()
        migration = (ROOT / 'windows/MIGRATE-AI.md').read_text()
        self.assertIn('(MIGRATE-AI.md)', guide)
        self.assertIn('Migrate-ExistingAI.ps1', migration)
        self.assertIn('migrate-ai.ps1', migration)
        self.assertIn('Wikipedia', migration)


if __name__ == '__main__':
    unittest.main()
