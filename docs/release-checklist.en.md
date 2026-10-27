<div align="center">

[简体中文](release-checklist.md) · **English**

</div>

# Release checklist

This describes required release checks, not a claim that a version has passed all of them. Keep actual progress records locally; never commit user data or credentials.

1. Set `version` and `buildNumber` in `package.json`, confirm scope, and commit the intended source.
2. Run service/native regressions; check real Agent monitoring, input requests, completion holds and task ordering.
3. Run `npm run package:macos`; verify bundled runtime, relocation, fresh settings, consent revocation and matching main/helper build metadata.
4. Test installation and upgrades in an independent environment; record supported systems and host versions.
5. Complete signing, notarization and stapling; regenerate final archives/checksums and inspect downloads.
6. Review Apache-2.0, NOTICE, runtime and asset terms, including rights to redistribute adapted renders.
7. Complete bilingual README, installation/usage guides, release notes, screenshots and demos. Check privacy descriptions, attribution and contact details.
8. Update the Draft Release, pin its target to `release-manifest.json`'s source commit and upload final DMG, ZIP, `SHA256SUMS` and manifest.
9. Download draft assets again and verify checksums. After explicit maintainer confirmation, make the repository public and publish the Release as separate actions. Verify anonymous downloads, manual/terminal/Agent installation and bilingual links. Do not automate this approval away.

GitHub Actions validates and stores short-lived build artifacts; it does not publish releases. CI artifacts and release downloads are separate. Public installation links must point to the confirmed published Release.
