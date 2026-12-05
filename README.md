# Psitta

[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.x-0175C2?logo=dart)](https://dart.dev)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Release](https://img.shields.io/badge/Release-v0.3.0-blue)](https://github.com/Antoine-Lagache/psitta/releases/tag/v0.3.0)

**Psitta** is an open-source language learning application built with Flutter.
It combines vocabulary study and sentence practice with a custom spaced
repetition system: words introduce vocabulary, while groups of related sentences
provide practice with shared grammatical structures.

The project explores both language learning and the engineering behind a study
application. Its learning engine has an explicitly documented mathematical model,
with separate layers for the interface, application workflows, learning rules,
and persistence, so each part can evolve independently.

The current release focuses on **Japanese**, with vocabulary, sentence and kana-writing exercises. It includes **1,297 words, 1,380 sentence groups (3,452 sentences) and 309 kana exercises**, with furigana, English meanings and translations, and Japanese audio.

Psitta is actively developed. Future updates will bring improvements and new
features. Follow the [release notes](https://psitta.net/release-notes.html) for
changes as they become available.

[Download](https://psitta.net/#download) · [Website](https://psitta.net) ·
[Release notes](https://psitta.net/release-notes.html) · [Documentation](docs/index.md) ·
[Report an issue](https://github.com/Antoine-Lagache/psitta/issues)

<p align="center">
  <img src="PSITTA.png" alt="Psitta — Language Learning App" width="440">
</p>

## Current features

- Separate word, sentence and kana sessions, with answer grading and review intervals.
- Pre-generated Japanese audio for every word, sentence and kana exercise, played offline.
- Related sentences share a group-level schedule and individual exposure state.
- Pause/resume and local persistence of answers and learning progress.
- Today's and all-time activity statistics, progress by exercise type and a daily streak.
- Session profiles (Kana learning, First sentences, Advanced learning and an
  editable Custom profile) that set new exercises per session, the review limit
  and which session types are shown.
- Settings for the theme and the learning day start, plus a full progress reset
  and a local database backup and restore. Backups from older versions are
  migrated when restored.
- Bundled Japanese fonts, source links and offline license notices.

New installations start with the Kana learning profile: each session
introduces at most seven kana and three words, plus due reviews. These are
per-session limits, not an enforced daily quota.

Reviews become available at their scheduled time, rather than being grouped
into a daily batch. A new session in the evening can therefore include reviews
that were not due in the morning. You can study in short sessions throughout
the day and pause unfinished sessions to resume later. Resuming keeps the
existing session's exercise list; newly due exercises are selected when starting
a new session.

The custom SRS model is documented; its learning effectiveness has not been
empirically established. Psitta is a study aid, not a complete Japanese course.

Audio files are generated in advance and bundled with the app; there is no
text-to-speech at runtime. Progress stays in the local database; cloud sync is
not implemented.

## Download

**[Download Psitta v0.3.0](https://github.com/Antoine-Lagache/psitta/releases/tag/v0.3.0)**.
Downloads are public and do not require a GitHub account.

| Platform | Download and installation |
|---|---|
| Android | Open `Psitta-android.apk` and allow installation from your browser or file manager if requested. |
| Windows x64 | Download the installer or portable ZIP from the release page. Extract the ZIP completely before running `psitta.exe`. |
| Linux amd64 | Install the `.deb` package with your software installer, or use the portable tar.gz. Tested on Ubuntu 24.04; other distributions are not validated. |

Windows binaries are unsigned and may trigger SmartScreen or antivirus alerts.
Android releases use the permanent Psitta signing key. Updates must have a
compatible signature; old development installations may use a different key.
Do not uninstall an old installation with valuable progress without a verified backup.
Updates are installed manually; there is no automatic updater. Make a backup in
Settings before updating: after the update, older versions cannot open the database.

See the [release history](https://psitta.net/release-notes.html) for features and
limitations, and the release's `SHA256SUMS.txt` for file checksums.

## Platforms and release status

Published release: **v0.3.0**. Version in source: **0.3.0+5**.

| Platform | Current status |
|---|---|
| Android | Signed release tested on the maintainer's phone, including progress restoration during the development-key transition. |
| Linux | Package installation and application tested on Ubuntu 24.04. |
| Windows | Installer and application manually tested on Windows. |
| macOS / iOS | Experimental unsigned CI builds; not tested on devices or included in the public release. The iOS output is not an installable IPA. |
| Web app | Unsupported: persistence uses native SQLite and `dart:io`. The presentation website is hosted separately on GitHub Pages. |

These checks do not certify every device or OS version. CI runs formatting,
static analysis and tests. The five-platform [build workflow](docs/releases/builds.md)
produces temporary development artifacts; published downloads are in GitHub Releases.
See [Android signing](docs/releases/android_signing.md) for signing and release preparation.

## Build from source

Use **Flutter 3.47.2** (the build workflow version) and the native toolchain for
the chosen target. The lockfile requires Dart >=3.12 and Flutter >=3.44. Keep
`pubspec.lock` for reproducible package resolution.

```sh
git clone https://github.com/Antoine-Lagache/psitta.git
cd psitta
flutter pub get
flutter test tools/build_bundled_database.dart
flutter run
```

Generate the bundled database before running, testing or building a fresh
checkout. On Debian/Ubuntu, native audio compilation may additionally require
`libasound2-dev` alongside the Flutter Linux build prerequisites.

## Developer documentation

Start with the [documentation index](docs/index.md) for architecture, persistence,
and the SRS specification. The main layers are UI, Application controllers,
Domain learning rules, and Infrastructure persistence. Domain code is independent
of Flutter and SQLite. See [content sources](docs/content/content_sources.md) for corpus
provenance and [database generation](docs/content/bundled_database.md) for installation
and progress-preserving migration requirements.

### Bundled exercises and installation

`assets/content/v0_3/` contains the corpus bundled with the app. It comes from
`psitta-content` and is not edited by hand:

| File | Contents |
|---|---|
| `manifest.json` | Format version, sources, counts, checksums and the audio catalog |
| `html/word_exercises.jsonl.gz` | 1,297 ordered word exercises, each with separate `front_html` and `back_html` |
| `html/sentence_exercises.jsonl.gz` | 1,380 ordered groups containing 3,452 sentence instances, each with its own front and back |
| `html/character_exercises.jsonl.gz` | 309 kana exercises |
| `audio/` | 4,905 Ogg Vorbis files referenced from the card backs as `psitta://media/<sha256>` |

`tools/build_bundled_database.dart` runs the application migrations and the
release content migration ahead of distribution, generating
`assets/database/psitta.db.gz` and its checksum manifest. Both generated files
are ignored by Git; generate them before running tests, the app, or a build.
CI generates them automatically. A new installation verifies and atomically
copies this snapshot. It contains one learning bank: a frozen root commit holding
the 2,986 exercises and their content, the audio catalog, and a fresh progression
and FSRS state per exercise. The audio files themselves stay in the app's assets.
Existing databases are never replaced: they run their pending migrations, and a
0.1 or 0.2 database receives the bank while keeping its learning progress.

To test a clean install, clear application data or remove `psitta.db` from the
application-support directory.

The current export preserves the final 2026-10-19 word/group order and includes aligned
furigana, JMdict labels and Tatoeba links on all sentence cards. Fifteen justified
translation flags preserve the Tatoeba translation alongside a clearly labelled,
unverified AI suggestion. The upstream manifest still records `release_ready: false`
because contextual reading review is incomplete; integration does not certify
linguistic correctness.

Ten corrected word cards explicitly attribute sense selection and usage notes to
ChatGPT while retaining JMdict attribution for dictionary glosses. The corrected
reading of 訳 is やく. The recommended 4-word / up-to-3-group schedule is retained
as export metadata; the application does not enforce that joint timetable.

The bundled snapshot provides the initial content for new installations. Existing databases receive content and schema changes through versioned migrations that preserve learning progress. For the regeneration command and migration workflow, see
[bundled database generation](docs/content/bundled_database.md).

Run the same checks as CI with:

```bash
flutter test tools/build_bundled_database.dart
dart format --output=none --set-exit-if-changed lib test tools
flutter analyze
flutter test
```

---

## License

The application code is licensed under MIT; see [`LICENSE`](LICENSE).
The bundled learning content has separate source licenses. JMdict and OpenJLPT
use CC BY-SA 4.0, and the underlying Tatoeba sentences use CC BY 2.0 France.
The Psitta learning-content compilation and adaptations use CC BY-SA 4.0.
The Japanese audio is generated with the AivisSpeech voice 阿井田 茂 by 古山キリヲ,
whose model is licensed under ACML 1.0.
Consolidated credits and license references are accessible through
**Settings → About → Sources and licenses**. The shared CC BY-SA license,
EDRDG statement, required JMdict documentation and ACML 1.0 text are bundled in `assets/legal/`. See
[content sources](docs/content/content_sources.md) for provenance and maintenance notes.
