"""Validate the actual distribution payload, not the development-signed archive."""

from pathlib import Path
import plistlib
import subprocess
import sys
from tempfile import TemporaryDirectory

from release import require, tag_version


def verify(ipa, tag, build):
    version = tag_version(tag)
    with TemporaryDirectory() as directory:
        subprocess.run(['ditto', '-x', '-k', ipa, directory], check=True)
        app = Path(directory) / 'Payload/WineCellar.app'
        subprocess.run(['codesign', '--verify', '--strict', app], check=True)
        info = plistlib.loads((app / 'Info.plist').read_bytes())
        require(info['CFBundleIdentifier'] == 'com.toitoitoi99.winecellar', 'Unexpected bundle identifier.')
        require(info['CFBundleShortVersionString'] == version, 'Wrong marketing version.')
        require(info['CFBundleVersion'] == build, 'Wrong Cloud build number.')
        plistlib.loads((app / 'PrivacyInfo.xcprivacy').read_bytes())
        signed = plistlib.loads(subprocess.check_output(['codesign', '-d', '--entitlements', '-', '--xml', app]))
        profile = plistlib.loads(subprocess.check_output(['security', 'cms', '-D', '-i', app / 'embedded.mobileprovision']))
        require('ProvisionedDevices' not in profile and not profile.get('ProvisionsAllDevices'), 'Not App Store distribution.')
        for entitlements in (signed, profile['Entitlements']):
            require(entitlements['application-identifier'] == 'ZG54N35J58.com.toitoitoi99.winecellar', 'Wrong team or app.')
            require(entitlements['aps-environment'] == 'production', 'Expected production push notifications.')
            require(not entitlements.get('get-task-allow'), 'Debugging is enabled.')
        require(signed['com.apple.developer.icloud-container-environment'] == 'Production', 'Wrong iCloud environment.')
        require('CloudKit' in signed['com.apple.developer.icloud-services'], 'Missing CloudKit service.')
        require(signed['com.apple.developer.icloud-container-identifiers'] == ['iCloud.com.toitoitoi99.winecellar'],
                'Wrong iCloud container.')
        print(f'Verified Wine Cellar {version} ({build}): distribution signature, profile, privacy manifest, push and CloudKit.')


if __name__ == '__main__':
    verify(*sys.argv[1:])
