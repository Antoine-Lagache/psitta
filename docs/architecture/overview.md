[Documentation index](../index.md)

# Architecture overview

## Purpose

This document presents the main architectural blocks of Psitta and the
dependency rules between them. Internal behaviour is described in the dedicated
documents for each layer.

---

## Diagram

```mermaid
flowchart TD
    UI["UI / Presentation"] --> APP["Application / Controllers"]
    APP --> DOMAIN["Domain / Learning engine"]
    APP --> PERSISTENCE["Persistence"]
    PERSISTENCE --> DB[(SQLite)]
    PERSISTENCE -. "reconstructs state" .-> DOMAIN
```

---

## Reading the diagram

### [UI](ui_layer/ui.md)

The UI owns the Flutter application shell, asynchronous dependency bootstrap,
main navigation, Home, Learning, Statistics, Settings, and About screens, and
the content-rendering pipeline. It keeps transient presentation state such as
the selected tab, the visible card side, and a selected but unconfirmed grade.

### [Application](application_layer/application.md)

The Application layer exposes the use cases required by the UI. Its controllers
coordinate sessions, content loading, statistics, and persistence operations.

### [Domain](domain_layer/domain.md)

The Domain contains the learning rules: sessions, exercises, scheduling, SRS
state, sentence progression, grades, and answer history. It depends on neither
Flutter nor SQLite.

Learning content is represented by identifiers in the Domain. Its field and
media structure belongs to the Application layer.

### [Persistence](persistence_layer/persistence.md)

Persistence stores content, exercises, progression, history, and session state.
Repositories expose application-oriented operations while DAOs, mappers, and
persistence models remain internal to the layer.

### Utilities

`lib/utils` contains pure conversion helpers shared by the Domain and
Persistence layers, notably duration and timestamp conversions.

---

## Dependency rules

- UI code uses Application controllers and models; it does not execute SQL.
- Application controllers coordinate Domain objects and repositories.
- The Domain imports neither Flutter nor persistence code.
- SQL, database rows, and persistence-only models remain in Persistence.
- Persistence may depend on Domain types to reconstruct learning state.

The current controllers depend directly on concrete repository classes, and
content persistence maps to models defined in the Application layer. These are
current MVP boundaries; repository interfaces have not been introduced.

---

## Application composition

`AppDependencies` is the composition root. It opens the database (installing the
bundled snapshot on a fresh installation), applies schema migrations, and runs
`ReleaseContentMigration.migrateIfNeeded()`, which installs the v0.3 bank in an
existing database that lacks it and carries 0.1/0.2 progress over. This applies
to debug and release builds. It then constructs the repositories, controllers,
and content renderer and owns the database lifetime.

`main.dart` starts `PsittaApp`, whose root `MaterialApp` displays
`PsittaBootstrap`. The bootstrap creates `AppDependencies`, displays loading or
retryable failure states during initialization (with an explanation while the
content migration runs after an upgrade), and keeps the container alive
while the ready UI is mounted. It disposes the container with the widget. The
ready state builds `MainScreen`, which shares the long-lived session and
statistics controllers and content renderer with its feature screens.
