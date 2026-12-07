import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class GeneratorTests(unittest.TestCase):
    def run_creator(self, platform, *arguments, cwd):
        return subprocess.run(
            [str(ROOT / 'bin' / f'create-{platform}'), *arguments],
            cwd=cwd,
            capture_output=True,
            text=True,
        )

    def test_all_platforms_generate_standalone_projects(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            for platform in ('android', 'ios', 'harmony'):
                with self.subTest(platform=platform):
                    name = 'DemoTasks'
                    identifier = 'com.example.demotasks'
                    output = base / f'{platform} with spaces'
                    result = self.run_creator(
                        platform, name, identifier, '--output', str(output), cwd=base,
                    )
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertIn(identifier, (output / 'ARCHITECTURE.md').read_text())
                    readme = (output / 'README.md').read_text(encoding='utf-8')
                    self.assertTrue(readme.startswith(f'# {name}\n'))
                    self.assertIn(identifier, readme)
                    self.assertIn('## 架构设计', readme)
                    self.assertIn('## 开发规范', readme)
                    self.assertNotRegex(readme, r'__[A-Z_]+__')
                    self.assertTrue((output / '.gitignore').is_file())
                    self.assertFalse(list(output.rglob('*.tpl')))
                    self.assertFalse(list(output.rglob('.DS_Store')))

                    if platform == 'android':
                        domain = 'app/src/main/java/com/example/demotasks/features/todos/domain'
                        self.assertIn(domain, readme)
                        self.assertIn('./gradlew :app:assembleDebug', readme)
                        self.assertTrue((output / domain / 'TodoRepository.kt').is_file())
                        self.assertTrue(os.access(output / 'gradlew', os.X_OK))
                        self.assertTrue((output / 'gradle/wrapper/gradle-wrapper.jar').is_file())
                    elif platform == 'ios':
                        xcodeproj = output / f'{name}.xcodeproj'
                        self.assertIn(f'xcodebuild -project {name}.xcodeproj -scheme {name}', readme)
                        self.assertIn(identifier, (xcodeproj / 'project.pbxproj').read_text())
                        self.assertTrue((xcodeproj / f'xcshareddata/xcschemes/{name}.xcscheme').is_file())
                    else:
                        self.assertIn('hvigorw assembleHap', readme)
                        self.assertIn('entry/src/main/ets/pages/Index.ets', readme)
                        manifest = json.loads((output / 'AppScope/app.json5').read_text())
                        self.assertEqual(manifest['app']['bundleName'], identifier)
                        self.assertTrue((output / 'entry/src/main/ets/pages/Index.ets').is_file())

    def test_rerun_keeps_existing_project_intact(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            first = self.run_creator('ios', 'NamedApp', 'com.example.named', cwd=base)
            self.assertEqual(first.returncode, 0, first.stderr)
            project = base / 'NamedApp'
            sentinel = project / 'existing.txt'
            sentinel.write_text('Keep this', encoding='utf-8')
            readme = project / 'README.md'
            readme.write_text('# Local project instructions\n', encoding='utf-8')
            second = self.run_creator('ios', 'NamedApp', 'com.example.replaced', cwd=base)
            self.assertNotEqual(second.returncode, 0)
            self.assertIn('already exists', second.stderr)
            self.assertEqual(sentinel.read_text(), 'Keep this')
            self.assertEqual(readme.read_text(encoding='utf-8'), '# Local project instructions\n')
            self.assertIn('com.example.named', (project / 'ARCHITECTURE.md').read_text())

    def test_bad_input_creates_no_project(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            for name, identifier in (
                ('../BadApp', 'com.example.bad'),
                ('BadApp', 'com.example.class'),
                ('BadApp', 'com.example."escaped'),
            ):
                with self.subTest(name=name, identifier=identifier):
                    result = self.run_creator('android', name, identifier, cwd=base)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertEqual(list(base.iterdir()), [])


if __name__ == '__main__':
    unittest.main()
