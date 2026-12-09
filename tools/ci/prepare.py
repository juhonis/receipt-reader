"""Prepare the reviewed Windows build inputs on a fresh GitHub-hosted runner."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools/releases'))
from android import tool_invocation
from audit import (ANDROID_BUILD_TOOLS_VERSION, ANDROID_COMMAND_LINE_TOOLS_VERSION,
                   android_command_line_tools)


def run(arguments, env, **kwargs):
    command, child_env = tool_invocation(arguments, env)
    return subprocess.run(command, cwd=ROOT, env=child_env, check=True, **kwargs)


def install_kotlin_guard(gradle_home):
    target = gradle_home / 'init.d/receipt-reader-release.gradle'
    source = Path(__file__).with_name('kotlin-release-check.gradle').read_bytes()
    if target.exists():
        if target.read_bytes() != source:
            raise ValueError('Refusing to replace an existing Gradle release check')
        return target
    target.parent.mkdir(parents=True, exist_ok=True)
    with target.open('xb') as output:
        output.write(source)
    return target


def prepare_android_tools(android, packages, env):
    try:
        tools = android_command_line_tools(android)
    except ValueError:
        tools = None
    missing = [package for package in packages if not (android / package.replace(';', '/')).is_dir()]
    if tools is None:
        missing.append('cmdline-tools;' + ANDROID_COMMAND_LINE_TOOLS_VERSION)
    if missing:
        manager = (tools or android / 'cmdline-tools/latest') / 'bin/sdkmanager.bat'
        if not manager.is_file():
            raise ValueError('Install Android SDK command-line tools before CI setup')
        run([manager, '--sdk_root=' + str(android), '--licenses'], env, input='y\n' * 100, text=True)
        run([manager, '--sdk_root=' + str(android), *missing], env)
    tools = android_command_line_tools(android)
    print('Android verification command-line tools:', ANDROID_COMMAND_LINE_TOOLS_VERSION,
          '(' + str(tools) + ')', flush=True)


def prepare_flutter_sdk(sdk, pin, env):
    if not sdk.exists():
        run(['git', '-c', 'core.autocrlf=false', 'clone', '--depth=1', '--branch',
             pin['frameworkVersion'], 'https://github.com/flutter/flutter.git', sdk], env)
    actual = subprocess.check_output(['git', '-C', str(sdk), 'rev-parse', 'HEAD'], text=True).strip()
    if actual != pin['frameworkRevision']:
        raise ValueError('Flutter checkout differs from the reviewed commit')
    # A restored SDK is still a build input, not a reason to bypass verification.
    # Flutter's bootstrap regenerates its tracked root lockfile during normal use.
    run(['git', '-C', sdk, 'diff', '--quiet', '--exit-code', 'HEAD', '--', '.',
         ':(top,literal,exclude)pubspec.lock'], env)


def prepare(existing=False):
    if os.name != 'nt':
        raise ValueError('The audited release toolchain currently targets Windows runners')
    reviewed = json.loads((ROOT / 'third_party/dependencies.json').read_text(encoding='utf-8'))
    pin = reviewed['flutter']
    env = dict(os.environ)
    if existing:
        env.setdefault('JAVA_HOME', 'C:/Program Files/Android/Android Studio/jbr')
        entry = shutil.which('flutter.bat')
        if not entry:
            raise ValueError('Existing Windows Flutter was not found')
        sdk = Path(entry).resolve().parent.parent
    else:
        temporary = Path(env['RUNNER_TEMP']).resolve()
        sdk = temporary / 'receipt-flutter'
        prepare_flutter_sdk(sdk, pin, env)
    env['FLUTTER_ROOT'] = str(sdk)
    flutter = sdk / 'bin/flutter.bat'
    run([flutter, '--version'], env)
    command, child_env = tool_invocation([flutter, '--version', '--machine'], env)
    actual = json.loads(subprocess.check_output(command, env=child_env, encoding='utf-8'))
    if any(actual.get(key) != value for key, value in pin.items()):
        raise ValueError('Flutter/Dart/engine revisions differ from the reviewed toolchain')
    if not existing:
        # The APK wrapper passes the property through Flutter's -P support. Check
        # the real task setting as well, instead of trusting environment names.
        home = Path(env.get('GRADLE_USER_HOME') or str(Path.home() / '.gradle')).resolve()
        install_kotlin_guard(home)
        env['GRADLE_USER_HOME'] = str(home)
    android = Path(env.get('ANDROID_HOME') or env.get('ANDROID_SDK_ROOT') or
                   str(Path(env['LOCALAPPDATA']) / 'Android/Sdk')).resolve()
    if not android.is_dir():
        raise ValueError('Android SDK is not configured on this runner')
    env['ANDROID_HOME'] = env['ANDROID_SDK_ROOT'] = str(android)
    packages = ['platform-tools', 'platforms;android-35', 'platforms;android-36',
                'build-tools;' + ANDROID_BUILD_TOOLS_VERSION, 'ndk;' + reviewed['androidNdk']['version']]
    prepare_android_tools(android, packages, env)
    if not existing:
        run([flutter, 'precache', '--windows', '--android'], env)
    run([flutter, 'pub', 'get', '--enforce-lockfile'], env)
    run([flutter, 'build', 'apk', '--debug', '--config-only'], env)
    run([ROOT / 'android/gradlew.bat', '-p', ROOT / 'android', '-I',
         ROOT / 'tools/licenses/android-inventory.init.gradle', ':app:receiptLicenseInventory',
         '--console=plain'], env)
    # These downloads/builds are public dependencies only, with source/model hashes.
    run([sys.executable, ROOT / 'tools/windows_ocr/setup.py'], env)
    # Verification must fail on drift; CI never blesses regenerated license evidence.
    run([sys.executable, ROOT / 'tools/licenses/audit.py'], env)
    for name in ['receipt_domain', 'receipt_parser', 'receipt_storage']:
        command, child_env = tool_invocation([sdk / 'bin/dart.bat', 'pub', 'get', '--enforce-lockfile'], env)
        subprocess.run(command, cwd=ROOT / 'packages' / name, env=child_env, check=True)
    if 'GITHUB_PATH' in env:
        with Path(env['GITHUB_PATH']).open('a', encoding='utf-8') as output:
            output.write(str(sdk / 'bin') + '\n')
        with Path(env['GITHUB_ENV']).open('a', encoding='utf-8') as output:
            output.write(f'FLUTTER_ROOT={sdk}\nANDROID_HOME={android}\nANDROID_SDK_ROOT={android}\n')
            if not existing:
                output.write(f"GRADLE_USER_HOME={env['GRADLE_USER_HOME']}\n")


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--existing', action='store_true', help='Local rehearsal using installed SDKs')
    args = parser.parse_args()
    try:
        prepare(args.existing)
    except (ValueError, KeyError, OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(str(error)) from None
