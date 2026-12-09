# TMSP Deck (mobile)

The phone app of TORRENT-MEDIA-STREAM-PLAY: watch the videos on your PC from an Android phone or an iPhone, even
while they download. Pair it once with the PC (**Phones › Pair a phone** in the desktop app), on the same Wi-Fi.

Concept and roles: `../docs/tmsp-deck-concept.md`. Design: `../DESIGN/tmsp-deck/`. The PC's side:
`../app/p2pstream/deck/`.

```
flutter pub get
flutter test                    # core_test: tmsp/1 crypto (wrapdesk/1 + the PC's vectors), pairing codes, the session
flutter analyze
flutter build apk --debug       # Android
flutter build ipa               # iOS (on a Mac or a cloud Mac)
```

- **Version:** never edit `version:` in `pubspec.yaml` or `lib/version.dart` by hand. They are written from the PC
  app's `__version__` by `python ../app/tools/version.py --sync`: Windows, Android and iOS always have the same
  version and build (1.19.0 = build 11900).
- `lib/core/` is the protocol (tmsp/1, adapted from Desktop Deck's `desk_core`): `tmsp_crypto.dart`, `pair_uri.dart`,
  `link.dart`, `session.dart`. It has no Flutter in it.
- The role (Viewer / Remote) comes only from the PC, and the PC checks it on every command. The phone hiding a
  button is only for looks.
- Videos play with media_kit (libmpv), so MKV, HEVC and the rest work on both systems.
- `android/gradle.properties` turns Kotlin's incremental build off: the project is on D: and the pub cache on C:.
