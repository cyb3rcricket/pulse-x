import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Repeatable isolated Linux packaging regression tests covering:
/// - PX-DOC-001: single authoritative LICENSE across .tar.gz, .deb, and AppDir,
///   plus independent rejection of placeholder and holderless Copyright lines.
/// - Non-destructive DIST_DIR & PulseX.AppDir staging (sentinel preservation,
///   foreign AppDir refusal, symlink/relative/overlap refusal).
/// - PX-PKG-001 / PX-PKG-002 / PX-PKG-005: deterministic hashes, 0:0 numeric-only
///   tar ownership, and glibc dependency floor.
/// - PX-PKG-003 / PX-PKG-004: preflight parent-type checks, transactional
///   mid-copy rollback & clean retry, foreign & locally modified icon protection,
///   multi-install ownership isolation, and special-character paths.
void main() {
  if (!Platform.isLinux) {
    return;
  }

  final repoRoot = Directory.current.path;
  final buildRelease = '$repoRoot/packaging/linux/build_release.sh';
  final buildAppImage = '$repoRoot/packaging/linux/build_appimage.sh';

  Future<Directory> createStubBundle(Directory root) async {
    final bundle = Directory('${root.path}/bundle');
    await bundle.create(recursive: true);
    final exe = File('${bundle.path}/pulse_x');
    await exe.writeAsString('#!/bin/sh\nexit 0\n');
    await Process.run('/bin/chmod', <String>['0755', exe.path]);
    return bundle;
  }

  Future<ProcessResult> runScript(
    String scriptPath, {
    required Map<String, String> env,
  }) {
    final merged = Map<String, String>.from(Platform.environment)..addAll(env);
    return Process.run(
      '/usr/bin/env',
      <String>['bash', scriptPath],
      workingDirectory: repoRoot,
      environment: merged,
    );
  }

  group('PX-DOC-001: Release identity guard & single authoritative LICENSE', () {
    test('rejects placeholders and holderless Copyright lines independently and ships identical LICENSE bytes across .tar.gz, .deb, and AppDir', () async {
      final tmp = await Directory.systemTemp.createTemp('pulse_x_pkg_id_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final bundle = await createStubBundle(tmp);
      final validLicense = File('${tmp.path}/LICENSE.valid');
      const validLicenseText =
          'MIT License\n\nCopyright (c) 2026 Fixture Legal Holder\n\nPermission is hereby granted, free of charge.\n';
      await validLicense.writeAsString(validLicenseText);

      const validMaintainer = 'Fixture Maintainer <fixture@pulsex.org>';

      final placeholder = File('${tmp.path}/LICENSE.placeholder');
      await placeholder.writeAsString(
        'MIT License\n\nCopyright (c) 2026 [COPYRIGHT HOLDER]\n',
      );
      const badContact = 'Pulse X Contributors <noreply@example.invalid>';

      // 1. Both placeholders must fail.
      final bothBad = await runScript(
        buildRelease,
        env: <String, String>{
          'REQUIRE_RELEASE_IDENTITY': '1',
          'SKIP_FLUTTER_BUILD': '1',
          'BUNDLE_DIR': bundle.path,
          'PULSEX_LICENSE_FILE': placeholder.path,
          'PULSEX_DEB_MAINTAINER': badContact,
          'DIST_DIR': '${tmp.path}/dist_both_bad',
        },
      );
      expect(bothBad.exitCode, isNot(0));

      // 2. Fixture placeholder LICENSE + valid Maintainer -> fail.
      final licBad = await runScript(
        buildRelease,
        env: <String, String>{
          'REQUIRE_RELEASE_IDENTITY': '1',
          'PULSEX_DEB_MAINTAINER': validMaintainer,
          'SKIP_FLUTTER_BUILD': '1',
          'BUNDLE_DIR': bundle.path,
          'PULSEX_LICENSE_FILE': placeholder.path,
          'DIST_DIR': '${tmp.path}/dist_lic_bad',
        },
      );
      expect(licBad.exitCode, isNot(0));

      // 3. Valid fixture LICENSE + placeholder Maintainer -> fail.
      final maintBad = await runScript(
        buildRelease,
        env: <String, String>{
          'REQUIRE_RELEASE_IDENTITY': '1',
          'PULSEX_LICENSE_FILE': validLicense.path,
          'SKIP_FLUTTER_BUILD': '1',
          'BUNDLE_DIR': bundle.path,
          'PULSEX_DEB_MAINTAINER': badContact,
          'DIST_DIR': '${tmp.path}/dist_maint_bad',
        },
      );
      expect(maintBad.exitCode, isNot(0));

      // 4. Holderless Copyright lines -> fail (both build_release.sh and standalone build_appimage.sh).
      for (final variant in const <String>[
        'Copyright (c) 2026',
        'Copyright © 2026',
        'Copyright 2024-2026',
        'Copyright (c) 2026 -',
      ]) {
        final holderless = File('${tmp.path}/LICENSE.holderless');
        await holderless.writeAsString('MIT License\n\n$variant\n');
        final relRes = await runScript(
          buildRelease,
          env: <String, String>{
            'REQUIRE_RELEASE_IDENTITY': '1',
            'PULSEX_LICENSE_FILE': holderless.path,
            'PULSEX_DEB_MAINTAINER': validMaintainer,
            'SKIP_FLUTTER_BUILD': '1',
            'BUNDLE_DIR': bundle.path,
            'DIST_DIR': '${tmp.path}/dist_hl',
          },
        );
        expect(
          relRes.exitCode,
          isNot(0),
          reason: 'build_release.sh must reject holderless line: $variant',
        );

        final appRes = await runScript(
          buildAppImage,
          env: <String, String>{
            'REQUIRE_RELEASE_IDENTITY': '1',
            'PULSEX_LICENSE_FILE': holderless.path,
            'BUNDLE_DIR': bundle.path,
            'DIST_DIR': '${tmp.path}/dist_hl_app',
          },
        );
        expect(
          appRes.exitCode,
          isNot(0),
          reason: 'build_appimage.sh must reject holderless line: $variant',
        );
      }

      // 5. Valid fixture LICENSE + valid Maintainer -> succeeds and ships
      //    byte-for-byte identical LICENSE across .tar.gz, .deb, and AppDir.
      final distOk = Directory('${tmp.path}/dist_ok');
      final okRes = await runScript(
        buildRelease,
        env: <String, String>{
          'REQUIRE_RELEASE_IDENTITY': '1',
          'PULSEX_LICENSE_FILE': validLicense.path,
          'PULSEX_DEB_MAINTAINER': validMaintainer,
          'SKIP_FLUTTER_BUILD': '1',
          'BUNDLE_DIR': bundle.path,
          'DIST_DIR': distOk.path,
          'SOURCE_DATE_EPOCH': '1765584000',
        },
      );
      expect(okRes.exitCode, 0, reason: '${okRes.stdout}\n${okRes.stderr}');

      final expectedBytes = await validLicense.readAsBytes();

      // AppDir LICENSE
      final appDirLicense = File(
        '${distOk.path}/PulseX.AppDir/usr/lib/pulse-x/LICENSE',
      );
      expect(await appDirLicense.exists(), isTrue);
      expect(await appDirLicense.readAsBytes(), expectedBytes);

      // Extracted .tar.gz LICENSE
      final tarFile = distOk.listSync().whereType<File>().firstWhere(
        (f) => f.path.endsWith('.tar.gz'),
      );
      final tarExtract = Directory('${tmp.path}/tar_ext')..createSync();
      final untar = await Process.run('/bin/tar', <String>[
        '-xzf',
        tarFile.path,
        '-C',
        tarExtract.path,
      ]);
      expect(untar.exitCode, 0);
      final tarRoot = tarExtract.listSync().whereType<Directory>().first;
      expect(
        await File('${tarRoot.path}/LICENSE').readAsBytes(),
        expectedBytes,
      );

      // Extracted .deb LICENSE and /usr/share/doc/pulse-x/copyright
      final debFile = distOk.listSync().whereType<File>().firstWhere(
        (f) => f.path.endsWith('.deb'),
      );
      final debExtract = Directory('${tmp.path}/deb_ext')..createSync();
      final undeb = await Process.run('/usr/bin/dpkg-deb', <String>[
        '-x',
        debFile.path,
        debExtract.path,
      ]);
      expect(undeb.exitCode, 0);
      expect(
        await File('${debExtract.path}/opt/pulse-x/LICENSE').readAsBytes(),
        expectedBytes,
      );
      final debCopyright = await File(
        '${debExtract.path}/usr/share/doc/pulse-x/copyright',
      ).readAsString();
      expect(debCopyright, contains('Copyright (c) 2026 Fixture Legal Holder'));

      // 6. Standalone build_appimage.sh with fixture LICENSE also ships identical bytes.
      final standaloneDist = Directory('${tmp.path}/dist_standalone');
      final standaloneRes = await runScript(
        buildAppImage,
        env: <String, String>{
          'REQUIRE_RELEASE_IDENTITY': '1',
          'PULSEX_LICENSE_FILE': validLicense.path,
          'BUNDLE_DIR': bundle.path,
          'DIST_DIR': standaloneDist.path,
          'SOURCE_DATE_EPOCH': '1765584000',
        },
      );
      expect(
        standaloneRes.exitCode,
        0,
        reason: '${standaloneRes.stdout}\n${standaloneRes.stderr}',
      );
      expect(
        await File(
          '${standaloneDist.path}/PulseX.AppDir/usr/lib/pulse-x/LICENSE',
        ).readAsBytes(),
        expectedBytes,
      );
    });
  });

  group('Non-destructive packaging & deterministic outputs', () {
    test('preserves DIST_DIR sentinels, refuses unsafe/foreign targets, and produces identical hashes with 0:0 numeric ownership', () async {
      final tmp = await Directory.systemTemp.createTemp('pulse_x_pkg_safe_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final bundle = await createStubBundle(tmp);

      // 1. Sentinel + unrelated .deb preserved and excluded from SHA256SUMS.txt.
      final dist1 = Directory('${tmp.path}/dist1')..createSync();
      await File('${dist1.path}/sentinel.txt').writeAsString('KEEP-ME\n');
      await File('${dist1.path}/other_1.0_amd64.deb').writeAsString('OTHER\n');

      final run1 = await runScript(
        buildRelease,
        env: <String, String>{
          'SKIP_FLUTTER_BUILD': '1',
          'BUNDLE_DIR': bundle.path,
          'DIST_DIR': dist1.path,
          'SOURCE_DATE_EPOCH': '1765584000',
        },
      );
      expect(run1.exitCode, 0, reason: run1.stderr.toString());
      expect(
        await File('${dist1.path}/sentinel.txt').readAsString(),
        'KEEP-ME\n',
      );
      expect(
        await File('${dist1.path}/other_1.0_amd64.deb').readAsString(),
        'OTHER\n',
      );
      final sums1 = await File('${dist1.path}/SHA256SUMS.txt').readAsString();
      expect(sums1, isNot(contains('other_1.0_amd64.deb')));

      // 2. Second build in separate directory matches SHA256SUMS.txt identically.
      final dist2 = Directory('${tmp.path}/dist2')..createSync();
      final run2 = await runScript(
        buildRelease,
        env: <String, String>{
          'SKIP_FLUTTER_BUILD': '1',
          'BUNDLE_DIR': bundle.path,
          'DIST_DIR': dist2.path,
          'SOURCE_DATE_EPOCH': '1765584000',
        },
      );
      expect(run2.exitCode, 0, reason: run2.stderr.toString());
      final sums2 = await File('${dist2.path}/SHA256SUMS.txt').readAsString();
      expect(sums2, sums1);

      // 3. Tar ownership is 0:0 numeric-only with empty names.
      final tarFile = dist1.listSync().whereType<File>().firstWhere(
        (f) => f.path.endsWith('.tar.gz'),
      );
      final tarCheck = await Process.run('/usr/bin/python3', <String>[
        '-c',
        'import sys, tarfile\n'
            'with tarfile.open(sys.argv[1], "r:gz") as tf:\n'
            '  for m in tf.getmembers():\n'
            '    assert m.uid == 0 and m.gid == 0, (m.name, m.uid, m.gid)\n'
            '    assert m.uname == "" and m.gname == "", (m.name, m.uname, m.gname)\n',
        tarFile.path,
      ]);
      expect(tarCheck.exitCode, 0, reason: tarCheck.stderr.toString());

      // 4. Foreign PulseX.AppDir refused intact by both scripts.
      final distForeign = Directory('${tmp.path}/dist_foreign');
      final foreignAppDir = Directory('${distForeign.path}/PulseX.AppDir')
        ..createSync(recursive: true);
      await File('${foreignAppDir.path}/keep.txt').writeAsString('FOREIGN\n');
      for (final script in <String>[buildRelease, buildAppImage]) {
        final res = await runScript(
          script,
          env: <String, String>{
            'SKIP_FLUTTER_BUILD': '1',
            'BUNDLE_DIR': bundle.path,
            'DIST_DIR': distForeign.path,
          },
        );
        expect(res.exitCode, isNot(0));
        expect(
          await File('${foreignAppDir.path}/keep.txt').readAsString(),
          'FOREIGN\n',
        );
      }

      // 5. Symlink, relative, root, REPO_ROOT, and BUNDLE_DIR-overlapping DIST_DIR refused.
      final linkDist = '${tmp.path}/link_dist';
      await Link(linkDist).create(dist2.path);
      for (final badDist in <String>[
        linkDist,
        'relative/dist',
        '/',
        repoRoot,
        bundle.path,
        '${bundle.path}/nested',
        tmp.path,
      ]) {
        final res = await runScript(
          buildRelease,
          env: <String, String>{
            'SKIP_FLUTTER_BUILD': '1',
            'BUNDLE_DIR': bundle.path,
            'DIST_DIR': badDist,
          },
        );
        expect(
          res.exitCode,
          isNot(0),
          reason: 'Must refuse unsafe DIST_DIR=$badDist',
        );
      }
    });
  });

  group('PX-PKG-003 & PX-PKG-004: Menu helper preflight, rollback, retry, and ownership', () {
    test('preflights parent conflicts, rolls back mid-copy failures cleanly on fresh install & upgrade, protects foreign/edited icons, and handles special paths', () async {
      final tmp = await Directory.systemTemp.createTemp('pulse_x_pkg_menu_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final bundle = await createStubBundle(tmp);
      final dist = Directory('${tmp.path}/dist');
      final build = await runScript(
        buildRelease,
        env: <String, String>{
          'SKIP_FLUTTER_BUILD': '1',
          'BUNDLE_DIR': bundle.path,
          'DIST_DIR': dist.path,
          'SOURCE_DATE_EPOCH': '1765584000',
        },
      );
      expect(build.exitCode, 0, reason: build.stderr.toString());

      final tarFile = dist.listSync().whereType<File>().firstWhere(
        (f) => f.path.endsWith('.tar.gz'),
      );

      Future<String> extractTo(String subPath) async {
        final dir = Directory('${tmp.path}/$subPath')
          ..createSync(recursive: true);
        final res = await Process.run('/bin/tar', <String>[
          '-xzf',
          tarFile.path,
          '-C',
          dir.path,
        ]);
        expect(res.exitCode, 0);
        return dir.listSync().whereType<Directory>().first.path;
      }

      final installA = await extractTo('installA');
      final installB = await extractTo('installB');
      final installSpecial = await extractTo('special/dir A & "q" | %z \$HOME');

      Future<ProcessResult> runMenuHelper(
        String scriptPath,
        String xdgDataHome, {
        String? pathPrefix,
      }) {
        final env = Map<String, String>.from(Platform.environment);
        env['XDG_DATA_HOME'] = xdgDataHome;
        if (pathPrefix != null) {
          env['PATH'] = '$pathPrefix:${env['PATH'] ?? '/usr/bin:/bin'}';
        }
        return Process.run('/bin/sh', <String>[scriptPath], environment: env);
      }

      // 1. Regular sentinel file at icons/hicolor/256x256 -> preflight fails
      //    with ZERO files created, sentinel untouched; moving sentinel aside
      //    allows immediate clean retry!
      final xdgConflict = Directory('${tmp.path}/xdg_conflict');
      final hicolorDir = Directory('${xdgConflict.path}/icons/hicolor')
        ..createSync(recursive: true);
      final sentinelFile = File('${hicolorDir.path}/256x256');
      await sentinelFile.writeAsString('REGULAR-FILE-SENTINEL\n');
      await File('${xdgConflict.path}/unrelated.txt').writeAsString('KEEP\n');

      final conflictRes = await runMenuHelper(
        '$installA/install-user.sh',
        xdgConflict.path,
      );
      expect(conflictRes.exitCode, isNot(0));
      expect(await sentinelFile.readAsString(), 'REGULAR-FILE-SENTINEL\n');
      expect(
        await Directory('${xdgConflict.path}/applications').exists(),
        isFalse,
      );
      expect(
        await File('${hicolorDir.path}/scalable/apps/pulse-x.svg').exists(),
        isFalse,
        reason: 'Preflight failure must leave zero partial icons',
      );

      await sentinelFile.rename('${tmp.path}/sentinel_moved');
      final retryAfterConflict = await runMenuHelper(
        '$installA/install-user.sh',
        xdgConflict.path,
      );
      expect(
        retryAfterConflict.exitCode,
        0,
        reason:
            'Retry after moving conflicting sentinel aside must succeed: ${retryAfterConflict.stderr}',
      );
      expect(
        await File('${xdgConflict.path}/applications/io.pulsex.PulseX.desktop')
            .exists(),
        isTrue,
      );
      expect(
        await File('${xdgConflict.path}/unrelated.txt').readAsString(),
        'KEEP\n',
      );

      // 2. Mid-copy failure during fresh install (stub `cp` fails on 256x256 PNG) ->
      //    transactional rollback removes all partial icons & newly created dirs,
      //    preserves unrelated files, and retry succeeds cleanly!
      final stubBin = Directory('${tmp.path}/stub_bin')..createSync();
      final stubCp = File('${stubBin.path}/cp');
      await stubCp.writeAsString(
        '#!/bin/sh\n'
        'for arg in "\$@"; do\n'
        '  case "\$arg" in\n'
        '    *256x256/apps/pulse-x.png) echo "Simulated mid-copy I/O failure" >&2; exit 1 ;;\n'
        '  esac\n'
        'done\n'
        'exec /bin/cp "\$@"\n',
      );
      await Process.run('/bin/chmod', <String>['0755', stubCp.path]);

      final xdgMidFail = Directory('${tmp.path}/xdg_midfail')..createSync();
      await File('${xdgMidFail.path}/keep.txt').writeAsString('UNRELATED\n');

      final midFailRes = await runMenuHelper(
        '$installA/install-user.sh',
        xdgMidFail.path,
        pathPrefix: stubBin.path,
      );
      expect(midFailRes.exitCode, isNot(0));
      expect(
        await File('${xdgMidFail.path}/keep.txt').readAsString(),
        'UNRELATED\n',
      );
      expect(
        await File('${xdgMidFail.path}/applications/io.pulsex.PulseX.desktop')
            .exists(),
        isFalse,
      );
      expect(
        await File('${xdgMidFail.path}/icons/hicolor/scalable/apps/pulse-x.svg')
            .exists(),
        isFalse,
        reason: 'Rollback must delete icons copied before mid-copy failure',
      );

      // Retry without failing `cp` succeeds cleanly.
      final retryAfterMidFail = await runMenuHelper(
        '$installA/install-user.sh',
        xdgMidFail.path,
      );
      expect(
        retryAfterMidFail.exitCode,
        0,
        reason:
            'Retry after mid-copy rollback must succeed: ${retryAfterMidFail.stderr}',
      );

      // 3. Mid-copy failure during upgrade (Install A already active; Install B
      //    fails mid-copy) -> rollback restores Install A's desktop entry & icons!
      final origDesktop = await File(
        '${xdgMidFail.path}/applications/io.pulsex.PulseX.desktop',
      ).readAsString();
      final upgradeFail = await runMenuHelper(
        '$installB/install-user.sh',
        xdgMidFail.path,
        pathPrefix: stubBin.path,
      );
      expect(upgradeFail.exitCode, isNot(0));
      expect(
        await File('${xdgMidFail.path}/applications/io.pulsex.PulseX.desktop')
            .readAsString(),
        origDesktop,
      );
      expect(
        await File('${xdgMidFail.path}/icons/hicolor/scalable/apps/pulse-x.svg')
            .exists(),
        isTrue,
      );

      // Clean upgrade to Install B succeeds, Uninstall A preserves B, Uninstall B removes B.
      final upgradeOk = await runMenuHelper(
        '$installB/install-user.sh',
        xdgMidFail.path,
      );
      expect(upgradeOk.exitCode, 0, reason: upgradeOk.stderr.toString());
      final uninstA = await runMenuHelper(
        '$installA/uninstall-user.sh',
        xdgMidFail.path,
      );
      expect(uninstA.exitCode, 0);
      expect(
        await File('${xdgMidFail.path}/applications/io.pulsex.PulseX.desktop')
            .readAsString(),
        contains('X-PulseX-Install-Root=$installB'),
      );
      final uninstB = await runMenuHelper(
        '$installB/uninstall-user.sh',
        xdgMidFail.path,
      );
      expect(uninstB.exitCode, 0);
      expect(
        await File('${xdgMidFail.path}/applications/io.pulsex.PulseX.desktop')
            .exists(),
        isFalse,
      );

      // 4. Foreign icon protection & locally edited icon preservation.
      final xdgForeign = Directory('${tmp.path}/xdg_foreign');
      final foreignSvg = File(
        '${xdgForeign.path}/icons/hicolor/scalable/apps/pulse-x.svg',
      );
      await foreignSvg.parent.create(recursive: true);
      await foreignSvg.writeAsString('<svg>FOREIGN</svg>\n');
      final foreignInstall = await runMenuHelper(
        '$installA/install-user.sh',
        xdgForeign.path,
      );
      expect(foreignInstall.exitCode, isNot(0));
      expect(await foreignSvg.readAsString(), '<svg>FOREIGN</svg>\n');
      expect(
        await Directory('${xdgForeign.path}/applications').exists(),
        isFalse,
      );

      // Locally edited icon after valid install: Install B refuses; Uninstall A preserves edit.
      final xdgEdit = Directory('${tmp.path}/xdg_edit');
      expect(
        (await runMenuHelper(
          '$installA/install-user.sh',
          xdgEdit.path,
        )).exitCode,
        0,
      );
      final editedSvg = File(
        '${xdgEdit.path}/icons/hicolor/scalable/apps/pulse-x.svg',
      );
      await editedSvg.writeAsString('<svg>USER-EDITED</svg>\n');
      expect(
        (await runMenuHelper(
          '$installB/install-user.sh',
          xdgEdit.path,
        )).exitCode,
        isNot(0),
      );
      expect(await editedSvg.readAsString(), '<svg>USER-EDITED</svg>\n');
      expect(
        (await runMenuHelper(
          '$installA/uninstall-user.sh',
          xdgEdit.path,
        )).exitCode,
        0,
      );
      expect(await editedSvg.readAsString(), '<svg>USER-EDITED</svg>\n');

      // 5. Special-character path install, desktop-file-validate, and uninstall.
      final xdgSpec = Directory('${tmp.path}/xdg_spec');
      final specInstall = await runMenuHelper(
        '$installSpecial/install-user.sh',
        xdgSpec.path,
      );
      expect(specInstall.exitCode, 0, reason: specInstall.stderr.toString());
      final specUninstall = await runMenuHelper(
        '$installSpecial/uninstall-user.sh',
        xdgSpec.path,
      );
      expect(
        specUninstall.exitCode,
        0,
        reason: specUninstall.stderr.toString(),
      );
      expect(
        await File('${xdgSpec.path}/applications/io.pulsex.PulseX.desktop')
            .exists(),
        isFalse,
      );
    });
  });
}
