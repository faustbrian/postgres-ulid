# postgres-ulid

PostgreSQL functions for generating ULIDs with a 48-bit Unix-millisecond
timestamp and 80 cryptographically random bits.

```sql
\i generate_ulid.sql

SELECT generate_ulid();
```

The default result is the canonical 26-character Crockford Base32 ULID. The
generator uses the wall-clock time at the instant of generation and truncates
sub-millisecond precision as required by the timestamp representation.

The existing convenience formats are also available:

```sql
SELECT generate_ulid('uuid');
SELECT generate_ulid('base58');
SELECT generate_ulid('base32', 'account', '-');
```

These alternative and prefixed representations retain the same 128 ULID bits,
but only the unprefixed Base32 result is the canonical string representation.
Generation uses independent randomness, so ordering within the same
millisecond is not guaranteed.

## Tests

Load the implementation and run the SQL test file against a disposable
PostgreSQL database:

```sh
psql -X -v ON_ERROR_STOP=1 -f generate_ulid.sql -f generate_ulid_test.sql
```
