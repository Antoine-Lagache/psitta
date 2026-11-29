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

The legacy schema remains available to migration and release conversion only.

### Bank installation and session snapshots

- A commit is validated by the domain before the repository persists it; only a
  leaf may be editable. References must resolve at each commit boundary.
- Installation creates the local bank, one progression per active exercise, and
  its initial SRS state in one transaction.
- Session selection reads both queues against a single editorial snapshot.
  The recorded exercise set is immutable until the session ends. In v0.3 the
  installed head cannot change during an active session; answer persistence
  checks the stored membership instead of rebuilding the entire bank.
- Execution DAOs accept explicit read/write contexts. Repositories own
  transactions. The local media path is mutable but the hash is not.
- Settings resolve local preferences, then the bank's default profile, then
  application defaults. Streak state is strictly local.
