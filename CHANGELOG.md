# Changelog

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [0.16.2] - 2026-12-31

Needs Agentica 0.40.0 or later (`agentica = "0.40.0"` in `agentica.toml`); CI runs it on Agentica 0.46.0.

### Added

- `db_postgres`, the native PostgreSQL driver, comes prebuilt for Linux (x86_64 and arm64, glibc 2.28 or later), macOS 12 or later and Windows (x86_64): `agentica install`, `add` and `update` download it, and a program needs no C compiler for it. Where the file cannot be had, Agentica builds it from source as before; `AGENTICA_NATIVE_BUILD=db_postgres` always does.

### Fixed

- The native PostgreSQL driver reported a statement as failed (`server closed the connection unexpectedly`) when the server ended the connection right after the whole answer had come, a confirmed `COMMIT` included. It now gives the answer, and the reason that the server sent before it ended a connection (`57P01`).
- A statement of the native PostgreSQL driver whose task was cancelled while the statement was still being sent ran to its end, and the next one waited for it. The driver now sends the rest before the cancel request, unless a lock on the server holds it up, and asks again while the statement runs.
- Closing a PostgreSQL connection of the native driver while another task queried it could stop that task (`RUNTIME-NATIVE-CLOSED`) or make it wait on the socket of another connection. The query now ends with `postgres error: the connection is closed`.
- On the FFI driver of PostgreSQL, a statement after a cancelled one, or of another task, ran on the connection while the libpq call of the first still did, which broke the protocol. It now waits for that call to end.
- A task cancelled in a PostgreSQL call with its own `timeout_ms` left that limit on the connection. The next statement now puts the limit of the connection back.
- The cancel request of the native PostgreSQL driver with libpq 17 or later gave up after 5 seconds only when the server had accepted its connection. On Linux and macOS it now does when the server does not answer at all, too.
- PostgreSQL parameters of more than 1 GB in all are now an error (`postgres error: the parameters take more than 1 GB`). The server ended the connection, and a libpq without the fix of CVE-2025-12818 could write out of bounds.
- When libpq ran out of memory in the middle of a query, a connection of the native PostgreSQL driver that was still up answered every later statement with `another command is already in progress`. The next statement now reads the rest of that query first.
- The native PostgreSQL driver frees the notifications that come to a connection after a `LISTEN`; the memory of the process grew with them.
- A task cancelled in a query of the FFI driver of PostgreSQL could end the whole program with a segmentation fault: the parameters were freed while libpq still read them.

## [0.16.1] - 2026-12-20

Needs Agentica 0.40.0 or later (`agentica = "0.40.0"` in `agentica.toml`); CI runs it on Agentica 0.46.0.

### Added

- Agent Skill in `skills/db/SKILL.md` (with `references/` for ORM, pooling, migrations, and database differences) for AI agents writing programs that depend on `db`.

## [0.16.0] - 2026-12-20

Needs Agentica 0.40.0 or later (`agentica = "0.40.0"` in `agentica.toml`); CI runs it on Agentica 0.46.0.

### Added

- Read columns with `Db.int`, `Db.float`, `Db.text`, `Db.bool`, `Db.blob` and their `optional_` forms.
- `Db.constraint(e)` gives the violated constraint, key or columns when the database reports them.

## [0.15.0] - 2026-12-18

Needs Agentica 0.40.0 or later (`agentica = "0.40.0"` in `agentica.toml`); CI runs it on Agentica 0.46.0.

### Changed

- CI and the native SQLite prebuilt workflow use Agentica 0.46.0. Both manifests still select `pool-0.2.0`.

## [0.14.0] - 2026-12-02

Needs Agentica 0.40.0 or later (`agentica = "0.40.0"` in `agentica.toml`); CI runs it on Agentica 0.40.0.

### Added

- `Orm.decode_row(row, T.codec)` reads one `Db.Row` into a `T` by column name (NULL is `none` for an `Optional`), for a join or a select with aliased columns, and names the column that is missing or of the wrong type.
- `db_sqlite` also builds with SQLite 3.54.1 linked in (`-DDB_SQLITE_STATIC` and `native/sqlite_static.c`), on the five targets by `.github/workflows/native-prebuilt.yml`, for prebuilt files; a build from source still opens the system SQLite. The linked SQLite is thread-safe and has FTS3, FTS4 and FTS5, R*Tree, `dbstat`, the column metadata and math functions, and up to 250000 parameters, but cannot load extensions.

### Changed

- **Breaking:** the package needs Agentica 0.40.0: it depends on `pool-0.2.0` (was `pool-0.1.3`), whose module moved to `src/` because Agentica 0.40 imports a package's modules only from there, so with `pool-0.1.3` an app had to force `pool-0.2.0` with `override = true`; the property tests use `prop-0.5.0`, whose `Prop.of` makes the members of a struct in schema order. `DbPool` and the API of `pool` do not change.
- **Breaking:** the code of the Orm needs Agentica 0.35.0 or later: the check of the keys of an `Orm.patch` compares `JSON.Value`s with `!=`, which ignores key order since 0.35.0. On 0.35 `JSON.parse` and `JSON.encode` keep the key order, so the old check, which re-encoded both sides and counted on sorted keys, refused valid changes whose keys were not in the order of the schema.

## [0.13.0] - 2026-11-16

Needs Agentica 0.31.0 or later; CI runs it on Agentica 0.33.0.

### Changed

- **Breaking:** the package is the root of the repository again, so a dependency on db takes no `subdir`: `db = { git = "https://github.com/agentica-lang/agentica-db", tag = "TAG" }` (or `agentica add db https://github.com/agentica-lang/agentica-db --tag TAG`), with `TAG` 0.13.0 or later. The tags 0.4.0 to 0.12.0 keep the package in `src/db` and still need `subdir = "src/db"`. The imports and the API do not change. The root `agentica.toml` is no longer a workspace, and the property tests moved to `properties/`.
- The install docs: after a hand edit of the dependencies, `agentica update` writes `agentica.lock` and `deps/`; `agentica install` only restores `deps/` from an existing lock.
- The docs moved to https://www.agentica-lang.com/agentica-db/; the old agentica-lang.github.io links redirect there.
- The docs site takes the shared Agentica docs theme: the org icon, breadcrumbs, search tags and a sitemap with dates.
- The docs footer links all releases and the source of each page.

## [0.12.0] - 2026-11-16

Needs Agentica 0.31.0 or later; CI runs it on Agentica 0.33.0.

### Added

- A native MySQL and MariaDB driver on Linux (`[native.db_mysql]`, optional like the others): a query waits on the socket with no compute call, prepared statements are cached per connection (`Db.statement_cache` gives its counters) and rows come many per call; the url parameters `statement_cache`, `batch_rows` and `batch_bytes` set it up, and `AGENTICA_DB_MYSQL_DRIVER=native` or `ffi` picks a driver. Elsewhere, and without a C compiler, the FFI driver runs.

### Changed

- CI builds Agentica 0.33.0 (the minimum stays 0.31.0), the package uses pool 0.1.3, and the property tests use prop 0.4.2.
- The native SQLite and PostgreSQL modules are optional: without a C compiler a program prints Agentica's warning and runs the FFI drivers, instead of failing with `PKG-NATIVE-BUILD` (this lifts the compiler requirement of 0.6.0).

### Fixed

- `DbPool`: a block that runs past `lease_ms`, or whose caller is cancelled, stops its statement on PostgreSQL (a cancel request) and on MySQL and MariaDB (`KILL QUERY` from a connection of its own), as on SQLite; it no longer runs on the server until its end.
- SQLite (native and FFI drivers): a write on a connection while another write of it waits for a lock commits at once; the error of the waiting write could roll it back.

## [0.11.0] - 2026-11-14

Needs Agentica 0.31.0 or later.

### Changed

- **Breaking:** `Db.open` and `DbPool.Options` take the drivers of the program, and a program builds the native modules of the drivers it imports only (an app on SQLite no longer builds the PostgreSQL one, about 1 s of its first run): `Db.open("sqlite:app.db", [Sqlite.driver()])` with `import Sqlite from "pkg/db/sqlite"` (also `pkg/db/postgres` and `pkg/db/mysql`), and `DbPool.Options(url: ..., drivers: [...])`.
- A url whose driver was not passed is `db error: no driver for the url scheme ...`, and the error of an unknown scheme lists the schemes of the drivers passed (`expected sqlite:`), or says `no driver was given`.
- **Breaking:** `Db.open_sqlite`, `Db.open_postgres` and `Db.open_mysql` are `Sqlite.open`, `Postgres.open` and `Mysql.open`.
- **Breaking:** `Db.Connection` is a record of the functions of a connection, not an enum with a case per database: a match on `Db.Connection.Sqlite(...)` reads `conn.adapter` (a `Db.Adapter`), and `Db.statement_cache(conn)` gives the counters of the native drivers.
- **Breaking:** `Task.spawn_owning` can no longer hand a connection to another task: open it in the task that keeps it, or use a pool.

## [0.10.1] - 2026-11-14

Needs Agentica 0.31.0 or later.

### Fixed

- SQLite: a statement on a table that another connection made waits for a lock held at its prepare, instead of failing at once with `no such table`.
- SQLite native driver: a write whose plan grew between the two reads of its check (another connection changed the schema) runs in a normal call instead of reading past the check's arrays.

## [0.10.0] - 2026-11-13

Needs Agentica 0.31.0 or later.

### Changed

- **Breaking:** needs Agentica 0.31.0 or later: the sources use `private` (a file is public above a `private` line, so `export` before a declaration is gone) and the nested builtin names (`JSON.Value`, `JSON.Field`), and the errors of Agentica are records. The public names of the package do not change. CI tests with Agentica 0.31.0.
- **Breaking:** `DbPool` is built on the `pool` package of agentica-lang/packages (tag `pool-0.1.1`), and `src/pool` is gone from this repository. `DbPool` and its public names do not change, and a project that imports `db_pool` outside the workspace gets `pool` as a dependency of `db`. What changes for users of `DbPool`: cancelling a caller now cancels its block, and the connection is interrupted, closed and replaced (it ran on for up to `lease_ms` before); `lease_ms: 0` is valid and runs the block in the caller with no limit, a crash in it is then the caller's own, the check-in of the connection is not bounded, and a block still running when the drain of `DbPool.close` ends finds its connection closed (on SQLite its next call crashes the caller), while with a `lease_ms` above 0 it is cancelled and its caller gets `pool error: closed`; the errors of the pool have kinds (`pool.timeout.checkout`, `pool.timeout.lease`, `pool.full`, `pool.closed`) and the same texts; the error of a setting out of range says `checkout_ms must be at least 1, and lease_ms 0 or more` (it said `checkout_ms and lease_ms must be at least 1`); the first health check of a connection comes at the first tick after `health_ms` of idleness; a connection is opened in a task of the pool of its own, not in the task that started the pool; a task that has used the pool counts its crash as observed (the run exits 0 when it is the only unobserved crash; the crash still prints), until [agentica-lang/agentica#1522](https://github.com/agentica-lang/agentica/issues/1522) is fixed; `DbPool.Pool` has no public fields `jobs` and `control` any more. The messages of `with` and the settings with their defaults are the same.
- **Breaking, for the code of users:** `error(message)` in a `case` binds an `Error`, not a text. `Db.timeout?`, `DbPool.timeout?` and `Orm.classify` still take the text, so pass `e.message`. The messages of the failures are the same.
- `Db.transaction` gives the error of its block as it is, with its kind, code and cause (it gave a plain error with the same text before); a failed rollback is still added to the message after a semicolon.

## [0.10.0-alpha.1] - 2026-11-12

Needs Agentica 0.31.0-alpha.1 or later.

### Changed

- **Breaking:** needs Agentica 0.31.0-alpha.1 or later (the HTTP types of `std/http`, `Error` reserved); CI tests
  with Agentica 0.31.0-alpha.1.
- **Breaking:** `Orm.Error` is `Orm.Failure` (same cases), since Agentica 0.31 reserves the type name `Error`.

## [0.9.0] - 2026-11-12

Needs Agentica 0.30.0 or later.

### Changed

- **Breaking:** needs Agentica 0.30.0 or later: the sources are formatted with `agentica fmt` of 0.30.0, which uses its syntax (implicit returns, guards, one-line defs). CI tests with Agentica 0.30.0.

### Fixed

- The sources compile with the next Agentica, which refuses a method call right after the `end` of a `do` block
  (`CHECK-CHAIN-AFTER-END`); they still need Agentica 0.30.0 or later.

## [0.8.0] - 2026-11-08

Needs Agentica 0.27.0 or later.

### Added

- `AGENTICA_DB_MYSQL_DRIVER` is read by `Db.open` of a MySQL url: `ffi` (or unset) runs the FFI driver, the only one
  for now; `native` (which waits for agentica-lang/agentica#1193) and any other value are an error.
- `DbPool.Options` has `max_waiting` (default 1000, 0 or more; 0 lets nobody wait): how many callers may wait for a
  connection.

### Changed

- **Breaking:** needs Agentica 0.27.0 or later (the crypto builtins are the `OpenSSL` family there; `Migrate` uses
  `OpenSSL.Digest`). Checksums of migrations do not change.
- The MySQL adapter checks a statement without quotes, comments or `;` in a few VM steps, not about 60 for each byte
  (7000 for a typical insert): it runs at every call.
- The queue-full error of `DbPool.with` now ends with ` (max_waiting N)`, which says which limit was hit: a caller that
  compares the whole text with `==` must use `start_with?`.

## [0.7.0] - 2026-11-08

### Added

- A native PostgreSQL driver (`src/db/native/db_postgres.c`), the default for PostgreSQL urls: a cache of prepared
  statements per connection and many rows per call. A one-row query costs about half of the FFI driver's. Url
  parameters `statement_cache`, `batch_rows` and `batch_bytes`; `AGENTICA_DB_POSTGRES_DRIVER=native` or `ffi` picks the
  driver.
- With the native PostgreSQL driver, a query waits on the socket and takes no compute call, and a query after one that
  a cancelled task left on the connection cancels it on the server and goes on.
- With the native SQLite driver in WAL mode, `BEGIN` and a short write run on the scheduler, not on the compute pool.
- A `DbPool` of a SQLite file runs the WAL checkpoints in a task of its own, not in a `COMMIT`: options
  `checkpoint_frames`, `checkpoint_ms` and `checkpoint_cap`. A pool of 16 tasks posting short transactions serves about
  1.3 times the commits per second.
- `CacheStats.fallbacks` of the native SQLite driver (`Sqlite.statement_cache`): the short calls that left their
  statement to the compute pool.

## [0.6.0] - 2026-11-07

Needs Agentica 0.26.1 or later (native modules), and a C compiler where the package is first run or compiled.

### Added

- A native SQLite driver (`src/db/native/db_sqlite.c`, an Agentica native module): a cache of prepared statements per
  connection, a cached read run whole in one short call, and many rows per call. A one-row query and each row cost
  about a tenth of the FFI driver's. It is the default for SQLite urls. Agentica builds it with the system C compiler
  (`cc`, or `CC`; no SQLite headers) at the first run or `agentica compile` of a program that imports the package, a
  fetched package too, and keeps it in its package cache.
- The SQLite writers of a `DbPool` take turns at `Db.transaction`, in the order they came, instead of retrying
  `BEGIN IMMEDIATE` every few milliseconds; a writer waits for its turn up to `busy_timeout` (at most half of
  `lease_ms`).
- SQLite url parameters `statement_cache` (statements per connection, 100 by default, 0 for none), `batch_rows` and
  `batch_bytes` (what one call of the native driver gives); `AGENTICA_DB_SQLITE_DRIVER=native` or `ffi` picks the
  driver.

### Changed

- **Breaking:** needs Agentica 0.26.1 or later.
- **Breaking:** a program that imports `pkg/db/db` needs a C compiler (on Debian `gcc` and `libc6-dev`) at its first
  run or `agentica compile`, whether it uses SQLite or not: without one it fails with `PKG-NATIVE-BUILD`. Bytecode from
  `agentica compile` runs without a compiler, and with the FFI driver when the built library is gone.
- **Breaking:** `DbPool.Pool` is a pool of a private config, no longer `Pool[String, Db.Connection]` of `pkg/pool`:
  name it `DbPool.Pool`.

## [0.5.0] - 2026-11-06

Needs Agentica 0.25.0 or later.

### Changed

- **Breaking:** `Orm.schema(table, codec)` takes the codec of the struct, `Orm.schema("users", User.codec)`, and reads
  the members from `codec.members`; the `members` argument and `JSON.codec(User)` are gone. The package needs Agentica
  0.25.0 or later, which has `T.codec` and `Codec[T]` in place of `JSON.codec(T)` and `JSON.Codec[T]`.
- The `pool` dependency of `src/db` is pinned by the tag `0.4.0` and no longer by a commit.

## [0.4.0] - 2026-11-06

### Added

- `src/pool/`, a generic pool of resources and a package of its own (`import Pool from "pkg/pool/pool"`, installed
  alone with `subdir = "src/pool"`, no native library); the repository is now a workspace. `Pool.start`, `Pool.with`,
  `Pool.close` with a drain, `Pool.timeout?`: callers wait in line, the resource of a body that crashes or runs past
  `lease_ms` is checked in or ended and replaced, up to `max_overflow` more resources are made in a spike (ended after `overflow_idle_ms` of idleness), and idle
  resources are pinged and replaced by `max_age_ms` and `idle_ms`. See the Pool guide.
- `DbPool` (`import DbPool from "pkg/db/db_pool"`), a pool of database connections on the generic pool:
  `DbPool.start`, `DbPool.with` (the block gets a `Db.Connection`, so `Db`, `Orm` and `Migrate` work in it),
  `DbPool.close`, `DbPool.timeout?`. A transaction left open is rolled back when the connection comes back, a block
  that crashes or runs past `lease_ms` costs its connection, and idle connections are pinged. Sizes: 4 for SQLite, 10
  for PostgreSQL and MySQL, `max_overflow` for spikes; a private in-memory SQLite database allows one connection. See
  the Connection pool guide.
- `Db.connected?(conn)` (no round trip): whether the connection is open and the client library still has its link.
- `Migrate` (`import Migrate from "pkg/db/migrate"`): ordered migrations, each a version and sql statements or a
  function over the connection, applied by `Migrate.up` in one transaction each and recorded in a `schema_migrations`
  table with a checksum. A second run applies nothing; a changed, missing or out-of-order migration is an error. It
  runs on SQLite, PostgreSQL and MySQL. The Migrations guide lays them out one file per migration, with a test for a
  file that is missing from the list.
- SQLite urls take the parameters `journal_mode`, `foreign_keys`, `busy_timeout` and `fts5=required`
  (`sqlite:app.db?journal_mode=delete&foreign_keys=off`); `fts5=required` makes `open` fail when the system SQLite has
  no FTS5. A name that starts with `file:` is a SQLite URI and goes to SQLite as it is (`file:app.db?mode=ro`,
  `file::memory:?cache=shared`); the URI flag is on for every build.
- `timeout_ms` for every database: a url parameter (none by default) and a last argument of `Db.query` and
  `Db.execute` (`-1` takes the connection's, `0` has none). SQLite interrupts the statement and stops the wait for a
  lock (`sqlite error 9`), PostgreSQL sets `statement_timeout` (`57014`), MySQL sets `max_execution_time` for a SELECT
  (`3024`) and MariaDB `max_statement_time` (`1969`), with the client read and write timeouts as a backstop.
  `Db.timeout?(message)` recognizes these failures.
- `Db.in_transaction?(conn)` (no round trip) and `Db.healthy?(conn)` for the three databases.

### Changed

- SQLite reads rows with fewer VM steps: a step that gives a row no longer reads the clock or runs the lock rules (they
  run only when a step finds a lock), and the columns of a row are read in one loop. The `busy_timeout` window now starts
  at the first refusal, so the time a call queued for the compute pool before it no longer counts; `timeout_ms` is
  unchanged. The public API and the errors are the same.
- SQLite prepares each statement once: `Db.query` and `Db.execute` used to parse the sql twice (a probe to refuse a
  second statement, then the statement itself). A run of 10,000 selects takes about a fifth less time.
- **Breaking:** the packages moved to `src/db` and `src/pool`, and the root of the repository is only a workspace.
  A project that depends on `db` must name the folder: `db = { git = "https://github.com/agentica-lang/agentica-db",
  tag = "TAG", subdir = "src/db" }` (or `agentica add db https://github.com/agentica-lang/agentica-db --tag TAG
  --subdir src/db`), with `TAG` a release after 0.3.0 (0.3.0 and earlier keep the package at the root and take no
  `subdir`). The imports do not change (`pkg/db/db`, `pkg/db/db_pool`, `pkg/db/orm`, `pkg/db/migrate`), nor does
  the API. Inside `src/db`, the adapters moved to the folders `sqlite/`, `postgres/` and `mysql/` and `value.agc`
  and `milliseconds.agc` to `support/`; a project that imported those files directly (`pkg/db/sqlite`,
  `pkg/db/value`) must use the new paths.
- **Breaking:** `Postgres.Handle` and `Mysql.Handle` in `Db.Connection` are now the records `Postgres.Connection` and
  `Mysql.Connection` (the handle with the timeout of the connection and, for MySQL, the flavor of the server). Code that
  only passes the `Db.Connection` around is not affected.
- **Breaking:** a SQLite connection now opens with `journal_mode=wal` and `foreign_keys=on` (SQLite's own defaults
  were a rollback journal and foreign keys off). A file database stays in WAL mode once opened. Add
  `?journal_mode=delete&foreign_keys=off` to the url for the old behavior. The default `busy_timeout` stays 5000 ms. A
  WAL that a read-only database refuses is skipped when the url did not name a journal mode.
- **Breaking (default change):** a SQLite connection now also opens with the pragmas of Rails 8: `synchronous=normal`
  when the database is in WAL mode (SQLite's own `full` in any other mode), `mmap_size=134217728`, `cache_size=2000`
  (pages) and `journal_size_limit=67108864`. `synchronous=normal` in WAL does not sync the WAL file at each commit, so
  a power loss or an OS crash (not a crash of the process) can lose the last commits, but never corrupts the database.
  Add `?synchronous=full` to the url for the old durability, and `?mmap_size=0&cache_size=-2000&journal_size_limit=-1`
  for SQLite's own values of the others. The new url parameters are `synchronous` (`off`, `normal`, `full`, `extra`),
  `mmap_size`, `cache_size` and `journal_size_limit`; a bad value is a `sqlite error: ...`. `Db.transaction` already
  began with `BEGIN IMMEDIATE`, which is unchanged.
- **Breaking:** a `?` in a SQLite path now starts the parameters, so `a?b.db`, `q.db?` and the Windows `\\?\C:\...`
  prefix are no longer file names (`sqlite:file:a%3fb.db` is). A parameter that is not known is an error.
- CI now tests with Agentica 0.24.4 (pinned by sha256 on every OS), four test files at once. The package still needs
  Agentica 0.18.0 or later; `examples/users.agc` needs a newer one: it reads the `Bytes` body of `HttpRequest` and
  writes the `Bytes` body of `HttpResponse`, which came with the 0.19.0 series. The library itself uses no HTTP
  type.
- A SQLite statement that finds the database locked by another connection (or a table of a shared cache) waits by
  sleeping in its task and trying again, up to `busy_timeout` (default 5000 ms), and not inside SQLite: concurrent
  write transactions succeed with `AGENTICA_SCHEDULERS=1` or `2`, where they failed with `database is locked`.
  SQLite's own busy timeout is now 0, so `PRAGMA busy_timeout` shows 0.
  A write in a transaction that began with a plain `BEGIN` and has read is not waited for and fails at once with
  `database is locked` (SQLite 3.34 or later), so it cannot stall the other connection's `COMMIT`.
- **Breaking:** `Sqlite.open` gives a `Sqlite.Connection` (a record with the handle and the busy timeout), and the
  payload of `Db.Connection.Sqlite` is that type; `Sqlite.Handle` is no longer exported. `Db.open` is unchanged.

### Fixed

- `Db.transaction` no longer sends a ROLLBACK to a connection that is not in a transaction any more, so a SQLite write
  that times out inside one gives the timeout error alone, without `rollback failed: ... no transaction is active`.

## [0.3.0] - 2026-10-30

### Changed

- **Breaking:** needs Agentica 0.18.0 or later.
- **Breaking:** `Orm.find` and `Orm.one` give a builtin `Optional[T]` (`some(row)` or `none`); `Orm.Option` is gone.
- An Orm field can be an `Optional[T]` for a column that can be NULL: NULL reads as `none` and `none` writes a NULL.
  `JsonField[T]` stays for a column that may also be absent (not selected, or left alone by a write).
- The Orm error for a NULL in a field that cannot hold one says `NULL in a field that is not Optional or JsonField`.
- An Orm schema whose primary key is an `Optional` or a `JsonField` is a schema error: a NULL key would match no row.

## [0.2.0] - 2026-10-30

### Changed

- **Breaking:** needs Agentica 0.17.0 or later.
- **Breaking:** `Value.Blob` holds `Bytes` instead of `List[Int]`; a blob is read and bound without a list copy.
- CI runs the SQLite suite on macOS and Windows.

## [0.1.0] - 2026-10-29

First release. Needs Agentica 0.16.0 or later.

### Added

- `Db`: `open`, `query`, `execute`, `transaction[R]` and `close` over a `Connection`, with `Value` parameters bound to
  `?` placeholders. `Db` re-exports `Value` and `Row`.
- SQLite (`sqlite:PATH`, `sqlite::memory:`) through the system libsqlite3; a text with a NUL is stored whole.
- PostgreSQL (`postgres://`, `postgresql://`) through the system libpq, with SQLSTATE error codes.
- MySQL and MariaDB (`mysql://`, `mariadb://`) through the system libmariadb, with prepared statements, server error
  codes and TLS through `ssl_mode`. Tested with MariaDB 11 and MySQL 8.4.
- A connection is closed by `Db.close`, at the end of the task that opened it, or when `main` returns. A missing
  native library is an `error` from `open`.
- `Orm`, a small typed layer: `schema`, `check`, `query` and `query_as` read rows into plain structs; `insert`,
  `update`, `delete` and `patch` write them; `find` and a query builder (`from`, `where`, `where_eq`, `where_in`,
  `order_by`, `order_by_desc`, `limit`, `offset`, then `all`, `one`, `count`, `update_all`, `delete_all`). A column
  that is not in the schema is an error before any sql runs. `update_all` and `delete_all` refuse a query with no
  condition (`Orm.where(q, "1 = 1", [])` means every row).
- `Orm.classify(error_text)` gives an `Orm.Error` to `case` on (`BadRequest`, `Conflict`, `NotDecodable`, `Schema`,
  `Database`); a unique or foreign-key violation of any database is a `Conflict`.
- `examples/users.agc`: a web-handler style users API on the Orm, run by CI against SQLite.
- The behavior is specified as Gherkin features in `specs/`, run by `agentica test`; `make check` checks every file.
- A documentation site: https://agentica-lang.github.io/agentica-db/.

[unreleased]: https://github.com/agentica-lang/agentica-db/compare/0.12.0...HEAD
[0.13.0]: https://github.com/agentica-lang/agentica-db/compare/0.12.0...0.13.0
[0.12.0]: https://github.com/agentica-lang/agentica-db/compare/0.11.0...0.12.0
[0.11.0]: https://github.com/agentica-lang/agentica-db/compare/0.10.1...0.11.0
[0.10.1]: https://github.com/agentica-lang/agentica-db/compare/0.10.0...0.10.1
[0.10.0]: https://github.com/agentica-lang/agentica-db/compare/0.10.0-alpha.1...0.10.0
[0.10.0-alpha.1]: https://github.com/agentica-lang/agentica-db/compare/0.9.0...0.10.0-alpha.1
[0.9.0]: https://github.com/agentica-lang/agentica-db/compare/0.8.0...0.9.0
[0.8.0]: https://github.com/agentica-lang/agentica-db/compare/0.7.0...0.8.0
[0.7.0]: https://github.com/agentica-lang/agentica-db/compare/0.6.0...0.7.0
[0.6.0]: https://github.com/agentica-lang/agentica-db/compare/0.5.0...0.6.0
[0.5.0]: https://github.com/agentica-lang/agentica-db/compare/0.4.0...0.5.0
[0.4.0]: https://github.com/agentica-lang/agentica-db/compare/0.3.0...0.4.0
[0.3.0]: https://github.com/agentica-lang/agentica-db/compare/0.2.0...0.3.0
[0.2.0]: https://github.com/agentica-lang/agentica-db/compare/0.1.0...0.2.0
[0.1.0]: https://github.com/agentica-lang/agentica-db/releases/tag/0.1.0
