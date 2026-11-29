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
