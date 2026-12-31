# Databases: SQLite, PostgreSQL, MySQL / MariaDB

## URLs and drivers

| Database | Driver import | URL schemes | Direct open |
|---|---|---|---|
| SQLite | `import Sqlite from "pkg/db/sqlite"` (`Sqlite.driver()`) | `sqlite:PATH`, `sqlite::memory:`, `sqlite:file:...` (no `sqlite://`) | `Sqlite.open(path)` |
| PostgreSQL | `import Postgres from "pkg/db/postgres"` (`Postgres.driver()`) | `postgres://`, `postgresql://` | `Postgres.open(url_or_conninfo)` (required for libpq conninfo strings without a scheme) |
| MySQL / MariaDB | `import Mysql from "pkg/db/mysql"` (`Mysql.driver()`) | `mysql://`, `mariadb://` | `Mysql.open(url)` |

- Import only the driver(s) you use: each imported driver builds its native C module on first run (falls back to FFI with a warning if no C compiler is available; the PostgreSQL one is downloaded prebuilt by `agentica install`). Force a driver with `AGENTICA_DB_SQLITE_DRIVER`, `AGENTICA_DB_POSTGRES_DRIVER`, or `AGENTICA_DB_MYSQL_DRIVER` (`native` or `ffi`). MySQL's native driver runs on Linux only.
- `Db.statement_cache(conn)` returns `Optional[Db.CacheStats]` (`none` on FFI drivers).

## Placeholders and values

- Always use `?` placeholders on every database (PostgreSQL rewrites `?` to `$n`; `jsonb` `?`/`?|`/`?&` operators are unavailable—use `jsonb_exists*`).
- On PostgreSQL, cast placeholders when SQL context gives no type (`?::int`, `cast(? as text)`).
- `Db.query` and `Db.execute` take a `timeout_ms:` for one call; `Db.NO_TIMEOUT` lifts the limit of the URL (on MySQL and MariaDB the client backstop still cuts it).
- Only one statement per `Db.query`/`Db.execute` call; duplicate column names in a result are refused (alias them with `as`).
- **Booleans**: PostgreSQL returns `Db.Value.Bool`; SQLite and MySQL return `Db.Value.Int` (`0`/`1`). `Db.bool` and `Orm` accept both.
- **Floats**: SQLite stores `NaN` as `NULL`; MySQL rejects `NaN`/`Infinity`; PostgreSQL preserves them. Use `double` rather than 32-bit `float` in MySQL for precision.
- **Text with NUL**: allowed on SQLite; refused as bad input on PostgreSQL and MySQL.
- **Decimals, dates, UUIDs, JSON**: on PostgreSQL and MySQL, returned as `Db.Value.Text` (pass `Db.Value.Text` back in, or cast in SQL for numeric/decimal sums and averages).

## Per-database differences

### SQLite
- Defaults tuned for web apps: `journal_mode=wal`, `foreign_keys=on`, `busy_timeout=5000`, `synchronous=normal` (in WAL), `mmap_size=134217728`, `cache_size=2000`, `journal_size_limit=67108864`, `statement_cache=100`. Params after `?` are lowercase and case-sensitive (`fts5=required` checks FTS5 at open; `timeout_ms` bounds each statement).
- `sqlite:file:...` URIs pass `?` params to SQLite (`mode=ro`, `cache=shared`), not the adapter table; run `PRAGMA` after `open` to change settings. Paths containing `?` must use a `file:` URI with `%3f`.
- `Db.transaction` uses `BEGIN IMMEDIATE`. Do not run `PRAGMA busy_timeout = N` (it blocks the scheduler thread). A connection used after `Db.close` is a runtime error (`RUNTIME-NATIVE-CLOSED`), not an `error(...)`.
- Interrupting a write inside a transaction rolls back the whole transaction.

### PostgreSQL
- Uses system `libpq` (PostgreSQL 12+). Set `connect_timeout` in the URL so unreachable hosts do not hang.
- Adapter URL/conninfo params (stripped before `libpq`): `timeout_ms` (sets `statement_timeout`), `statement_cache` (`100`; set `0` behind transaction-mode poolers like PgBouncer < 1.21), `batch_rows` (`100`), `batch_bytes` (`262144`).
- `COPY` is not supported. `Db.healthy?` returns `true` even in a failed transaction; check `Db.in_transaction?` and `ROLLBACK` before reusing a raw connection.
- `Db.constraint(e)` reads the server's constraint name from `e.details` (independent of `lc_messages`)—always pass the original `Error`.

### MySQL / MariaDB
- Uses MariaDB Connector/C (`libmariadb.so.3`, not `libmysqlclient`). Use an IP/host address (`127.0.0.1`), never `localhost` (which selects the local Unix socket).
- URL params: `connect_timeout`, `timeout_ms`, `ssl_mode` (`verify` + `ssl_ca=PATH` checks the server; `required` accepts any certificate), `statement_cache` (`100`; set `0` behind session-switching proxies), `batch_rows` (`100`), `batch_bytes` (`262144`).
- Timeouts: MySQL uses `max_execution_time` (`SELECT` only, error `3024`); MariaDB uses `max_statement_time` (all statements, error `1969`). A URL `timeout_ms` also sets a fixed client read/write backstop of `timeout_ms` in whole seconds, rounded up, plus 10 (hitting it drops the connection with error `2013`).
- `Db.constraint(e)` extracts key/constraint names from English error `1062` / `1451` / `1452` messages. `Db.transaction` uses `START TRANSACTION` (transactions do not nest).
