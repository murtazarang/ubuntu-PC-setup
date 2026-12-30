import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]

class InstallerPolicyTests(unittest.TestCase):
    def test_winget_install_does_not_upgrade_existing_apps(self):
        for name in ('Install-Apps.ps1', 'Start-Setup.ps1'):
            text = (ROOT / name).read_text(encoding='utf-8')
            self.assertIn('--no-upgrade', text)
            self.assertIn('0x8A150061', text)
            self.assertIn('0x8A15010D', text)

    def test_requested_installers_and_no_pinned_driver(self):
        apps = (ROOT / 'Install-Apps.ps1').read_text(encoding='utf-8')
        drivers = (ROOT / 'Install-Drivers.ps1').read_text(encoding='utf-8')
        self.assertNotIn('FanControl_285_net_4_8_Installer.exe', apps)
        self.assertIn('https://release.signalrgb.com/Install_SignalRgb.exe', apps)
        self.assertIn('NVIDIA App', drivers)
        self.assertIn('Intel Driver & Support Assistant', drivers)
        self.assertNotIn('621.24-desktop', drivers)
        self.assertNotIn('gfx_win_101.9175.exe', drivers)

if __name__ == '__main__':
    unittest.main()

class LauncherTests(unittest.TestCase):
    def test_file_names_match_everywhere(self):
        script = (ROOT / 'installer/PC-Setup.iss').read_text(encoding='utf-8')
        built = dict(re.findall(r'Hardware == "(\w+)"\n  #define FileName "([\w-]+)"', script))
        self.assertEqual(built, {'NvidiaSingle': 'PC-3080-Setup', 'Intel': 'PC-B580-Setup', 'NvidiaDual': 'PC-3060-Setup'})
        for name in ('run.ps1', 'Start-Setup.ps1'):
            text = (ROOT / name).read_text(encoding='utf-8')
            for hardware, file in built.items():
                self.assertIn(f"{hardware} = '{file}.exe'", text)

    def test_scripts_for_windows_powershell_are_ascii(self):
        # Windows PowerShell 5.1 reads a file without a byte order mark in the local code page.
        for name in ('run.ps1', 'Start-Setup.ps1', 'installer/build.ps1'):
            self.assertTrue((ROOT / name).read_bytes().isascii(), name)
