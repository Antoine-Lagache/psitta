Psitta 0.3.0 adds Japanese audio to every exercise, introduces session profiles and moves the learning content into a learning bank.

## Audio

- Adds pre-generated Japanese audio to every word, sentence and kana exercise: 4,905 audio files, bundled with the app and playable offline.
- The voice is synthetic. It was generated with AivisSpeech and the voice 阿井田 茂 by 古山キリヲ (ACML 1.0 license). Credits are in Settings → About → Sources and licenses.

## Sessions and settings

- Splits Settings into two pages, General and Sessions. The About button sits beside them.
- Adds session profiles: Kana learning, First sentences, Advanced learning, and an editable Custom profile. New installations start with Kana learning. After an update, your previous session settings are kept in the Custom profile.
- Adds a learning day start, 04:00 by default. The daily streak, today's statistics and exercise completion use it instead of midnight.
- Gives the grade buttons consistent colors in every theme. Each button keeps the same position, even when a grade is not available.
- Explains on Home how to enable a session type when all of them are disabled.

## Learning banks and database updates

- Stores the learning content as a learning bank. This prepares future versions, such as content editing and several banks; 0.3 includes one bank.
- The first start after the update converts the database once, which can take a moment. Learning progress, answer history, sentence progress, sessions in progress and settings are preserved. Updating directly from 0.1 is supported.
- Backups made with 0.1 or 0.2 can be restored: they are migrated automatically after confirmation.
- Once updated, the database and its new backups cannot be opened by an older Psitta version. Make a backup before updating if you may want to go back.

## Downloads

Installers and portable builds for Android, Windows and Ubuntu are available on the [GitHub release page](https://github.com/Antoine-Lagache/psitta/releases/tag/v0.3.0). macOS and iOS builds remain experimental and are not supported device-tested releases.

As before, learning data remains on the user's device. Keep an external copy of a database backup if it must be preserved across devices.
