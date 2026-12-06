import gzip
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import audit


class NoticeTests(unittest.TestCase):
    def test_source_hashes_match_lf_and_crlf_but_detect_content_changes(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / 'pubspec.yaml'
            lf = b'name: synthetic\nversion: 0.2.0+14\n'
            source.write_bytes(lf)
            expected = audit.source_file_digest(source)
            self.assertEqual(expected, audit.digest(lf))
            source.write_bytes(lf.replace(b'\n', b'\r\n'))
            self.assertEqual(audit.source_file_digest(source), expected)
            self.assertNotEqual(audit.file_digest(source), expected)
            source.write_bytes(lf.replace(b'+14', b'+15'))
            self.assertNotEqual(audit.source_file_digest(source), expected)

    def test_review_validation_uses_canonical_source_hashes(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / 'pubspec.yaml'
            lf = b'name: synthetic\nversion: 0.2.0+14\n'
            source.write_bytes(lf.replace(b'\n', b'\r\n'))
            sdk = root / 'sdk'
            version = sdk / 'bin/cache/flutter.version.json'
            version.parent.mkdir(parents=True)
            version.write_text('{"frameworkVersion":"test"}')
            third = root / 'third_party'
            third.mkdir()
            notices = b'Exact notice bytes\r\n'
            third.joinpath('NOTICES.txt').write_bytes(notices)
            manifest = {'inputs': {'pubspec.yaml': audit.digest(lf)},
                        'flutter': {'frameworkVersion': 'test'},
                        'noticeSha256': audit.digest(notices), 'dartRuntimePackages': []}
            third.joinpath('dependencies.json').write_text(json.dumps(manifest))
            with patch.object(audit, 'ROOT', root), patch.object(audit, 'THIRD', third), \
                    patch.object(audit, 'config_packages', return_value={'flutter': sdk / 'packages/flutter'}):
                self.assertEqual(audit.load_review(), manifest)
                source.write_bytes(lf)
                self.assertEqual(audit.load_review(), manifest)
                source.write_bytes(lf.replace(b'+14', b'+15'))
                with self.assertRaisesRegex(ValueError, 'pubspec.yaml'):
                    audit.load_review()

    def test_analyzer_selection_requires_exact_revision_and_complete_tools(self):
        with tempfile.TemporaryDirectory() as directory:
            sdk = Path(directory)
            latest = sdk / 'cmdline-tools/latest'
            pinned = sdk / 'cmdline-tools' / audit.ANDROID_COMMAND_LINE_TOOLS_VERSION
            for tools in [latest, pinned]:
                (tools / 'bin').mkdir(parents=True)
                for name in ['apkanalyzer.bat', 'sdkmanager.bat']:
                    (tools / 'bin' / name).touch()
            latest.joinpath('source.properties').write_text('Pkg.Revision=8.0\n')
            with self.assertRaisesRegex(ValueError, 'cmdline-tools;23.0'):
                audit.android_command_line_tools(sdk)
            latest.joinpath('source.properties').write_text('Pkg.Revision=23.0\n')
            self.assertEqual(audit.android_command_line_tools(sdk), latest)
            pinned.joinpath('source.properties').write_text('Pkg.Revision = 23.0\n')
            self.assertEqual(audit.android_command_line_tools(sdk), pinned)
            pinned.joinpath('bin/apkanalyzer.bat').unlink()
            latest.joinpath('source.properties').write_text('Pkg.Revision=24.0\n')
            with self.assertRaises(ValueError):
                audit.android_command_line_tools(sdk)

    def test_verifiers_use_prepared_build_tools_even_with_newer_sdk_tools(self):
        with tempfile.TemporaryDirectory() as directory:
            sdk = Path(directory)
            for version in [audit.ANDROID_BUILD_TOOLS_VERSION, '37.0.0']:
                tools = sdk / 'build-tools' / version
                tools.mkdir(parents=True)
                for name in ['aapt2.exe', 'apksigner.bat']:
                    (tools / name).touch()
            with patch.object(audit, 'android_sdk', return_value=sdk):
                self.assertEqual(audit.android_build_tools(),
                                 sdk / 'build-tools' / audit.ANDROID_BUILD_TOOLS_VERSION)

    def test_missing_or_incomplete_pinned_build_tools_never_fall_back(self):
        with tempfile.TemporaryDirectory() as directory:
            sdk = Path(directory)
            newer = sdk / 'build-tools/37.0.0'
            newer.mkdir(parents=True)
            for name in ['aapt2.exe', 'apksigner.bat']:
                (newer / name).touch()
            with patch.object(audit, 'android_sdk', return_value=sdk):
                with self.assertRaisesRegex(ValueError, 'Install Android SDK build-tools;'):
                    audit.android_build_tools()
                pinned = sdk / 'build-tools' / audit.ANDROID_BUILD_TOOLS_VERSION
                pinned.mkdir()
                (pinned / 'aapt2.exe').touch()
                with self.assertRaisesRegex(ValueError, 'Install Android SDK build-tools;'):
                    audit.android_build_tools()

    def test_release_permissions_allow_explicit_lan_and_reject_storage_or_other_access(self):
        expected = ("uses-permission: name='fi.juhonis.receipt_reader.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION'\n"
                    "uses-permission: name='android.permission.CAMERA'\n"
                    "uses-permission: name='android.permission.INTERNET'\n")
        audit.verify_permissions(expected)
        for permission in ['android.permission.ACCESS_NETWORK_STATE', 'android.permission.READ_MEDIA_IMAGES',
                           'android.permission.READ_CONTACTS']:
            with self.subTest(permission=permission), self.assertRaisesRegex(ValueError, 'unexpected permissions'):
                audit.verify_permissions(expected + f"uses-permission: name='{permission}'\n")
        with self.assertRaises(ValueError):
            audit.verify_permissions('')

    def test_upstream_ranges_are_utf8_byte_offsets(self):
        prefix = 'ä'.encode()
        expected = 'Copyright Ä; all terms retained.'.encode()
        index = json.dumps({'Example': {'start': len(prefix), 'length': len(expected)}})
        self.assertEqual(list(audit.notice_sections(index, prefix + expected)), [('Example', expected)])

    def test_invalid_ranges_are_refused(self):
        for start, length in [(-1, 2), (0, 0), (True, 2), (0, 4), ('0', 2)]:
            with self.subTest(start=start, length=length), self.assertRaises(ValueError):
                list(audit.notice_sections(json.dumps({'Example': {'start': start, 'length': length}}), b'123'))

    def test_aar_notices_and_nested_jar_notices_are_both_retained(self):
        jar, aar = io.BytesIO(), io.BytesIO()
        with zipfile.ZipFile(jar, 'w') as z:
            z.writestr('META-INF/NOTICE', b'Nested copyright and conditions')
        with zipfile.ZipFile(aar, 'w') as z:
            z.writestr('classes.jar', jar.getvalue())
            z.writestr('third_party_licenses.json', '{"Example":{"start":1,"length":5}}')
            z.writestr('third_party_licenses.txt', b'xterms')
        self.assertEqual(set((origin, raw) for _, origin, raw in audit.embedded_notices(aar)), {
            ('third_party_licenses.txt', b'terms'),
            ('classes.jar!/META-INF/NOTICE', b'Nested copyright and conditions'),
        })

    def test_packaged_notices_must_include_native_and_full_dart_terms(self):
        with tempfile.TemporaryDirectory(prefix='receipt-notice-test-') as directory:
            root = Path(directory)
            application = b'MIT License\nApplication copyright and complete terms\n'
            root.joinpath('LICENSE').write_bytes(application)
            sdk = root / 'sdk'
            flutter = sdk / 'packages/flutter'
            flutter.mkdir(parents=True)
            version = sdk / 'bin/cache/flutter.version.json'
            version.parent.mkdir(parents=True)
            version.write_text('{"frameworkVersion":"test"}')
            flutter.joinpath('LICENSE').write_text('Copyright example\nComplete redistribution conditions\n', newline='\n')
            third = root / 'third_party'
            third.mkdir()
            native = b'Native copyright and complete terms\n'
            third.joinpath('NOTICES.txt').write_bytes(native)
            manifest = {'inputs': {}, 'flutter': {'frameworkVersion': 'test'},
                'noticeSha256': audit.digest(native), 'dartRuntimePackages': [
                    {'name': 'flutter', 'source': 'sdk', 'noticeFile': 'LICENSE',
                     'noticeSha256': audit.file_digest(flutter / 'LICENSE')}]}
            third.joinpath('dependencies.json').write_text(json.dumps(manifest))
            with patch.object(audit, 'ROOT', root), patch.object(audit, 'THIRD', third), \
                    patch.object(audit, 'config_packages', return_value={'flutter': flutter}):
                full = application + native + (flutter / 'LICENSE').read_bytes()
                self.assertEqual(audit.verify_notices(gzip.compress(full)), full.decode())
                with self.assertRaisesRegex(ValueError, 'omit application MIT license'):
                    audit.verify_notices(gzip.compress(native + (flutter / 'LICENSE').read_bytes()))
                with self.assertRaisesRegex(ValueError, 'omit Dart text'):
                    audit.verify_notices(gzip.compress(application + native + b'Copyright stub only'))
                with self.assertRaisesRegex(ValueError, 'omit native notices'):
                    audit.verify_notices(gzip.compress(application + (flutter / 'LICENSE').read_bytes()))
                third.joinpath('NOTICES.txt').write_bytes(b'Truncated terms')
                with self.assertRaisesRegex(ValueError, 'Changed or missing native notices'):
                    audit.load_review()


if __name__ == '__main__':
    unittest.main()
