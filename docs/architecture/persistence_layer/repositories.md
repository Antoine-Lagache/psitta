# Persistence repositories

Repositories coordinate DAO operations and mapper calls in a shared transaction.
The runtime API uses typed local progression IDs and exact editorial change IDs.

- SQL belongs in DAOs, never repositories.
- Mappers do not access the database.
- The domain does not depend on infrastructure.
- Multi-DAO transactions are coordinated by repositories.
- Exercise reconstruction is shared by selection and session restoration.
- Release conversion and old-schema migration are isolated from runtime repositories.

Content is loaded by exact ContentId. Exercise selection uses a learning bank
and shares its BankState across a batch. Sessions retain their original bank
and commit context. Progress resets preserve editorial content and preferences.

Runtime repositories only use the 0.3 schema. The 0.2 tables exist only
transiently, under the `legacy_` prefix, until the release content migration
attaches their learner data to the bank.

`LearningBankRepository.getStateAt` rebuilds the editorial state by reading and
decoding every change of the commit chain. The state of a frozen commit cannot
change, so it is cached per database connection. An editable draft head is
applied on top of the cached state of its frozen parent, so only the draft's
changes are read again. Settings and session selection rely on this cache.

### Bank installation and session snapshots

- A commit is validated by the domain before the repository persists it; only a
  leaf may be editable. References must resolve at each commit boundary.
- Installation creates the local bank, one progression per active exercise, and
  its initial SRS state in one transaction.
- Session selection reads both queues against a single editorial snapshot.
  The recorded exercise set is immutable until the session ends. A session
  stays valid while its commit is in the lineage of the bank head: in v0.3 only
  session profiles change after the root. Answer persistence checks the stored
  membership instead of rebuilding the entire bank.
- Execution DAOs accept explicit read/write contexts. Repositories own
  transactions. A media hash never changes.
- `AppSettingRepository` holds global settings and the streak state. It reads and writes
  the learning day start (`DayStart`), shared by the streak, the statistics and the settings.
  `SessionProfileRepository` reads the bank's session profiles and writes
  profile changes into the bank's single draft, created on the first edit.
