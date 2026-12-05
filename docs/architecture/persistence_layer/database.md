[Documentation index](../../index.md)

# SQLite database

## Purpose

The SQLite schema stores the learning banks, the local media catalog, learner
progression, answer history, session statistics, and the snapshot required to
resume an unfinished session.

```mermaid
flowchart TD
    BANK["Learning bank and frozen commits"] --> CHANGES["Bank changes: content, sentences, exercises, session profiles"]
    BANK --> PROGRESS["Exercise progress and FSRS state"]
    CHANGES --> PROGRESS
    PROGRESS --> HISTORY["Answer history"]
    PROGRESS --> SESSION["Session result and resume snapshot"]
```

This is an aggregate view rather than a table-level entity diagram. The
version 3 schema is described table by table in the
[0.3 schema](../database_schema_v0.3.md).

## Schema areas

| Area | Tables | Role |
|---|---|---|
| Bank | `learning_bank`, `bank_commit`, `bank_change` | Installed banks, their commit chain, and the editorial changes (JSON payloads) |
| Media | `media` | Local catalog of media files, identified by SHA-256 |
| Progress | `exercise_progress`, `srs_state`, `sentence_instance_progress` | One local progression per bank exercise, its FSRS card, and per-sentence state |
| History | `exercise_history` | Immutable submitted-answer events, optionally tied to a sentence change |
| Session | `session_result`, `session_result_status_count`, `active_session_exercise` | Aggregate statistics and unfinished-session snapshots |
| Preferences | `app_setting` | Global key/value settings and the daily streak |

Learning content lives only in `bank_change`. Each `exercise_progress` row
points to the exact change that defines its exercise, and the repository
expects it to own exactly one `srs_state` row. SQLite enforces the references
but not that required existence. Business rules on commits and changes, such as
one change per entity and per commit, are validated in Dart rather than by SQL
constraints.

## Persistent and reconstructed state

The database stores enough information to reconstruct domain aggregates, but it
does not serialize an in-memory object graph.

- Exercise identity, subtype configuration, and FSRS card state are persistent.
- The FSRS row stores `state`, nullable `step`, `stability`, `difficulty`,
  `due`, and nullable `last_review`. Dates are UTC microseconds since the Unix
  epoch so due queries use integer comparisons without ISO string ordering
  edge cases. `due` is always present; `last_review` is null until the first
  answer.
- Normal exercise loading derives `newExercise` versus `toReview` from the
  FSRS `last_review`, which stays null until the first answer.
- An unfinished session stores its exact per-exercise status and remaining
  sentence `trainingCount` in `active_session_exercise`.
- `Session` and `SessionScheduler` instances are reconstructed in memory and
  are never stored directly.
- Session results remain after completion; active-session rows are removed.

## Referential integrity

Foreign keys are enabled for every native connection by
`PsittaSqliteOpenFactory`, because SQLite's foreign-key setting belongs to a
connection rather than to the database file.

Learner rows cascade from their owner: deleting a bank removes its progress and
sessions, and deleting a progression removes its FSRS state, sentence progress,
history, and snapshot rows. References to editorial changes and commits use
`ON DELETE RESTRICT`, so a change still used by progress, history, or a session
cannot be deleted. Media rows are shared by hash and never cascade.

## Opening and migration

`SqliteDatabase.open()` is idempotent for an already open wrapper:

1. resolve the application-support directory;
2. install the verified bundled snapshot if `<application-support>/psitta.db` is absent;
3. open the database through the custom native factory;
4. initialise `sqlite_async`;
5. read `PRAGMA user_version`;
6. apply each newer registered migration in version order;
7. update `user_version` in the same transaction as its migration.

If initialisation or migration fails, the newly created database object is
closed and the error is rethrown. `close()` releases it and resets the wrapper,
allowing a later call to reopen the database.

`V1InitialSchema` creates the original schema. `V2Schema` replaces the legacy
SRS table, reconstructs one FSRS card per exercise by replaying answer history
in timestamp and history-ID order, excluding sentence-training answers, then
converts all retained history grades to the four FSRS rating codes. This keeps
the Psitta 0.2.0 data migration in one versioned, atomic step. The runner
applies each migration in a transaction and advances `user_version` atomically.
The project uses one migration file/class for each database schema version;
all schema changes required by a version belong in that migration. V2 covers
Psitta 0.2.0. V3 creates the 0.3 bank, media and progress schema, identical to
`docs/architecture/database_schema_v0.3.sql` (a test compares them), and keeps
0.2 learner data under the `legacy_` prefix. The separate v0.3 content
migration runs after schema migration because it must read the packaged
release data. In one transaction, before the app services are created, it
matches legacy exercises to the v0.3 corpus, drops the legacy tables, installs
the frozen bank root and attaches the learner's progress. The startup screen
explains the wait while it runs. Its thousands of rows are written with
`executeBatch`: one round trip to the SQLite isolate per row would make it last
tens of seconds on the UI isolate. See the
[0.3 schema](../database_schema_v0.3.md) for the matching rules.

A migration is frozen once a Psitta release containing it has been published,
because learner databases may already be at that version: later schema changes
must then be added as a new ordered migration. Until that release, the migration
of the version under development (currently V3, for 0.3) may still be edited
directly; regenerate the bundled snapshot after each change. Each published
release also adds a frozen schema fixture under `assets/database/history/`.

Initial v0.3 release content is built into a bundled database using this same
migration registry and the release importer. See
[bundled database generation](../../content/bundled_database.md) for
regeneration, installation recovery, and future schema/content updates.

