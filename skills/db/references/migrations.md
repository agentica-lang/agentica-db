# Migrations (`pkg/db/migrate`)

Run `Migrate.up` once at startup before serving requests, from a single process (concurrent runs race on the history table primary key, and on PostgreSQL can race on `create table if not exists` / `pg_type`).

## API

- `Migrate.sql(version: Int, name: String, statements: List[String]) -> Migrate.Migration`: runs each statement with `Db.execute` (no parameters).
- `Migrate.code(version: Int, name: String, body: Fn[Db.Connection, Result[Void]]) -> Migrate.Migration`: runs a function inside the migration's transaction.
- `Migrate.up(conn: Db.Connection, migrations: List[Migrate.Migration], table: String = "schema_migrations") -> Result[List[Int]]`: applies unrecorded migrations in order, returning the versions applied (`[]` if already up to date). Use a custom `table` (letters, digits, `_`, not starting with a digit) for independent migration histories.

## Rules and caveats

- **History integrity**: `up` refuses (with `migrate error: ...`) if versions are not positive and strictly ascending, if an applied migration is missing, renamed, or has a different SQL checksum, if a pending migration has a lower version than an applied one, or if `name` is empty or > 255 bytes.
- **Never edit or rename an applied migration**: add a new migration instead. There is no `down`.
- **Code migrations**: checksum covers only the `name` (body changes are not detected). `body` already runs inside a transaction—do not call `Db.transaction` inside it.
- **Errors**: `Migrate.up` wraps database errors as `migrate error: ...` strings, so `Db.constraint(e)` will not see PostgreSQL constraint details on errors from `Migrate.up`.
- **MySQL / MariaDB DDL**: statements like `create table` and `alter table` auto-commit immediately on MySQL, so a later failure in the same migration leaves DDL applied without a history row. Put each DDL statement alone in its own migration and make repeats idempotent (`create table if not exists`, `drop table if exists`).
- **SQLite `foreign_keys`**: `PRAGMA foreign_keys = off` is a no-op inside a transaction, so it does nothing inside a migration; run it before `Migrate.up` if needed.
- **Recommended layout**: one file per migration (`migrations/m0001_create_users.agc` exporting `migration()`) plus a `migrations.agc` listing them in order, with a test asserting the file count matches the list length.

```agentica
import Db from "pkg/db/db"
import Migrate from "pkg/db/migrate"
import Sqlite from "pkg/db/sqlite"

def seed(tx: Db.Connection) -> Result[Void]
  try Db.execute(tx, "insert into users (name) values (?)", [Db.Value.Text("Ana")])
  ok()
end

def run() -> Result[Void]
  conn = try Db.open("sqlite::memory:", [Sqlite.driver()])
  list = [
    Migrate.sql(1, "users", ["create table users (id integer primary key, name text not null)"]),
    Migrate.code(2, "seed", &seed),
  ]
  puts(try Migrate.up(conn, list))
  puts(try Migrate.up(conn, list))
  Db.close(conn)
  ok()
end

def main() -> Void
  case run()
    ok(_) -> puts("done")
    error(e) -> IO.warn(e.message)
  end
end
```

```output
[1, 2]
[]
done
```
