# CLAUDE.md — Psitta Flutter app

@AGENTS.md

Public repository. Do not add private planning or unpublished content details here.

## Checks (mirror CI, Flutter 3.47.2)

```sh
flutter pub get --enforce-lockfile
flutter test tools/build_bundled_database.dart   # required first; regenerate after schema/importer/content changes
dart format lib test tools                        # page width 90; CI fails on any diff — run before every commit
flutter analyze
flutter test [path]
```

## Layering

- ui → application (controllers) → domain + infrastructure/persistence → SQLite.
- `lib/domain/` imports neither Flutter nor sqlite. SQL only in persistence (DAOs); repositories are the API.
- Composition root: `lib/app_dependencies.dart`. No state-management package: plain controllers,
  `ValueNotifier`/`ChangeNotifier`, `setState`/`FutureBuilder`. Keep it that way unless agreed.
- Prefer `package:psitta/...` imports.

## Code conventions

- Catch with `on Object` (lint), clean up, `rethrow`. No `print`.
- Inject time (`DateTime Function()? now`) instead of calling `DateTime.now()` in logic; store UTC microseconds.
- `third_party/dart_fsrs` is vendored and must stay unmodified; adapt in `lib/domain/srs/`.

## Database & migrations

- Migrations implement `DatabaseMigration`, are registered in `migration_registry.dart`, and run
  atomically with `PRAGMA user_version`. Never edit a released migration (v1, v2); add a new version.
  The migration of the unreleased version (v3 until 0.3 ships) may still be edited in place.
- v3 produces exactly the 0.3 schema; 0.2 learner data waits under `legacy_*` tables until
  `ReleaseContentMigration` attaches it to the bank and drops them (one transaction).
- `docs/architecture/database_schema_v0.3.sql` is executed by tests (`createTarget()`); changing it
  changes test fixtures — keep it consistent with the migrations.
- `assets/database/history/*.db` are the frozen databases shipped by each release (content, no
  learner data), used by migration tests: never modify; add one per release (see its README).
- Generated `psitta.db.gz` and its manifest are git-ignored; `bundled_database_test` detects stale snapshots.

## Content & media

- Bundled corpus: `assets/content/v0_3/` (JSONL.gz HTML + manifest + audio). Do not hand-edit;
  it comes from the content pipeline.
- Media URIs: `psitta://media/<sha256>` (legacy `media://` is only normalized on input).

## Tests

- Persistence tests: `PersistenceTestDatabase` (temp file DB, migrated) and `test/**/support` fixtures.
- Domain tests are pure Dart; UI tests use `testWidgets`.

## Docs and commits

- `docs/index.md` is the entry point. Docs describe current code; label planned items as planned.
  One topic and one compact Mermaid diagram per doc. Update docs touched by a change.
- Commits: `type(scope): summary` (feat, fix, refactor, test, docs, style).
