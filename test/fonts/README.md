# Source Serif 4 render fixtures

These are test-only static instances of Adobe Source Serif 4 **4.005**. They are
not declared in `pubspec.yaml` and are not shipped with the application.

Upstream: [Adobe release 4.005R](https://github.com/adobe-fonts/source-serif/releases/tag/4.005R),
commit `2823e993c53fca27c5c8749f529b56a5a7c77b6b`.

- Input: `VAR/SourceSerif4Variable-Roman.ttf` at that commit.
- Input SHA-256: `14d360ee1b76655da9276628b229e11671bc1f5d1083636144db6677d452cf55`.
- Licence: upstream `LICENSE.md`, copied into [OFL.txt](OFL.txt) with trailing whitespace removed.
- Generated with fontTools 4.68.0 `instantiateVariableFont`, pinning `opsz=20`
  (the upstream default) and `wght` to each value below. Both axes are fully
  pinned: the output has no `fvar` table. Verified `OS/2.usWeightClass` equals
  the intended weight and each output has a different hash.
- Instancing is a modification under the OFL. To respect the reserved name
  “Source”, internal name records 1/3/4/6/16/21/25 replace `Source Serif 4`,
  `SourceSerif4` and `SourceSerif` with `DFOI Fixture Serif` / `DFOIFixtureSerif`.
  Copyright, licence and attribution records are retained. File names and
  Flutter loader aliases describe the original typeface; glyphs are not replaced
  with a substitute typeface.

| File suffix | Static weight | Existing Flutter family |
| --- | --- | --- |
| Regular | 400 | SourceSerif4_regular |
| Medium | 500 | SourceSerif4_500 |
| SemiBold | 600 | SourceSerif4_600 |
| Bold | 700 | SourceSerif4_700 |

SHA-256 of the checked-in fixture bytes:

```text
e9644aa17659d75f2f91c6cfd490bdfabef30f4f5fa97c9d5a91cbcf4147ac6c  SourceSerif4-Regular.ttf
abee45ffae560f76173060b57c072b31453322ef3102098a2f08d71c301bef5d  SourceSerif4-Medium.ttf
fab5847bb68b8915a74d5e1f49a2c775714aeb37a4eddd2a646d0f4ff808e804  SourceSerif4-SemiBold.ttf
1617c6926d01a85f961fa7086d4b832b74ef847c443dd3c949826aa0495ee417  SourceSerif4-Bold.ttf
```

## Running the renders

From the repository root, only normal Flutter dependency installation is needed:

```sh
flutter pub get
flutter test test/dfoi_297_test.dart test/dfoi_298_test.dart test/dfoi_299_render_test.dart test/customer_hub_unread_test.dart test/customer_pharmacist_profile_test.dart test/booking_loading_test.dart test/dfoi_300_test.dart
flutter test
```

No font download, developer font cache, copying into `build/`, or Python setup is
needed to run tests. FontTools was used only to prepare these fixtures.

`test/support/render_fonts.dart` preloads all four weights in `setUpAll`, before
widget tests create Google Fonts styles. It preserves the existing family aliases
and exercises actual Google Fonts asset loading with runtime fetching disabled.
Its temporary manifest, runtime-fetch setting and asset mock are restored after
loading; Flutter's standard test asset handler is reinstated so package icons
continue to load. Successful engine/Google Fonts registrations remain loaded for
the process, as required by their caches. Suites restore their runtime-fetch policy
in `tearDownAll`. Invoke this helper before installing custom asset mocks.

Debug PNGs go to ignored `build/` (including `build/dfoi-297-render`,
`build/dfoi-298-render`, `build/dfoi-299-render`, and `build/dfoi-300-render`).
Curated `docs/` images are retained and no longer overwritten.

See [verification and known limitations](../../docs/dfoi-327-verification.md).
