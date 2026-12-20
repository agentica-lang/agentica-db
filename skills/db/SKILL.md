---
name: db
description: Use the Agentica `db` package (`pkg/db/*`) to query SQLite, PostgreSQL, or MySQL/MariaDB, decode rows into structs, run typed ORM CRUD, manage transactions, migrations, and connection pools, and handle database errors. Use when writing or editing an Agentica program that depends on `db`. Do not use for developing the `agentica-db` repository itself.
---

# Agentica `db`

## Imports and opening

Import only the modules and drivers your program uses:

- `import Db from "pkg/db/db"` (re-exports `Db.Value`, `Db.Row`, `Db.Connection`, `Db.Driver`, `Db.Adapter`, `Db.CacheStats`)
- `import Orm from "pkg/db/orm"` (re-exports `Orm.Failure`)
- `import DbPool from "pkg/db/db_pool"`
- `import Migrate from "pkg/db/migrate"`
- Drivers (import only what you pass to `Db.open` or `DbPool.Options`): `pkg/db/sqlite` (`Sqlite.driver()`), `pkg/db/postgres` (`Postgres.driver()`), `pkg/db/mysql` (`Mysql.driver()`).

Open one connection with `Db.open(url, [Sqlite.driver()])` and close it with `Db.close(conn)`. In a server or multi-task app, start a pool once in `main` with `DbPool.start(DbPool.Options(url: url, drivers: [Sqlite.driver()]))` and borrow connections per request with `DbPool.with(pool) do |conn| ... end`.

```agentica
import Db from "pkg/db/db"
import Orm from "pkg/db/orm"
import Sqlite from "pkg/db/sqlite"

struct User
  id: Int = 0
  name: String
  age: Optional[Int] = none
end

def run() -> Result[Void]
  conn = try Db.open("sqlite::memory:", [Sqlite.driver()])
  try Db.execute(conn, "create table users (id integer primary key, name text not null unique, age integer)", [])
  try Db.transaction(conn) do |tx|
    try Db.execute(tx, "insert into users (name, age) values (?, ?)", [Db.Value.Text("Ana"), Db.Value.Int(31)])
    ok()
  end

  users = try Orm.query_as(conn, "select id, name, age from users where age > ?", [Db.Value.Int(20)]) do |row|
    Orm.decode_row(row, User.codec)
  end

  puts(users)
  rows = try Db.query(conn, "select count(*) as n from users", [])
  puts(try Db.int(rows[0], "n"))
  case Db.execute(conn, "insert into users (name) values (?)", [Db.Value.Text("Ana")])
    ok(_) -> puts("inserted")
    error(e) -> puts(Db.constraint(e))
  end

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
[User(id: 1, name: "Ana", age: some(31))]
1
some("users.name")
done
```

## Task -> Use this

| Task | Use this |
|---|---|
| Whole row into a struct (joins, aliases, custom SQL) | `Orm.query_as(conn, sql, params) do \|row\| Orm.decode_row(row, T.codec) end` |
| One column from a `Db.Row` | `Db.int`, `Db.float`, `Db.text`, `Db.bool`, `Db.blob`; for NULL use `Db.optional_int`, `Db.optional_float`, `Db.optional_text`, `Db.optional_bool`, `Db.optional_blob` |
| Typed CRUD & query builder without SQL | `Orm.schema("users", User.codec)`, `Orm.check`, `Orm.find`, `Orm.from` `\|>` `Orm.where_eq`/`where_in`/`where`/`order_by`/`limit`/`offset` `\|>` `Orm.all`/`one`/`count`, `Orm.insert`/`update`/`patch`/`delete`/`update_all`/`delete_all` |
| Atomic multi-statement work | `Db.transaction(conn) do \|tx\| ... end` (passes `tx`; rolls back on `error`) |
| Identify which constraint failed | `Db.constraint(e)` on the original `Error` (returns `Optional[String]`) |
| Classify failure for HTTP status / handling | `Orm.classify(e.message)` (`BadRequest`, `Conflict`, `NotDecodable`, `Schema`, `Database`), `Db.timeout?(e.message)`, `DbPool.timeout?(e.message)` |
| Schema migrations at startup | `Migrate.sql`, `Migrate.code`, `Migrate.up(conn, migrations)` |
| Shared DB access across tasks / requests | `DbPool.start`, `DbPool.with`, `DbPool.close` |

## Mistakes to avoid

- **Splicing values into SQL**: Always use `?` placeholders on every database (never `$1`, never string interpolation) and pass `List[Db.Value]`. For `IN (...)`, generate only the `?, ?, ?` marks from the list length and bind the values.
- **Writing custom row/column decoders**: Do not pattern-match `row["col"]` by hand; use `Orm.decode_row(row, T.codec)` for structs and `Db.int`/`Db.text`/etc. (or `Db.optional_*`) for single columns.
- **Searching error message strings**: Do not substring-match errors for constraint names, conflicts, or timeouts; use `Orm.classify(e.message)`, `Db.constraint(e)`, `Db.timeout?(e.message)`, and `DbPool.timeout?(e.message)`.
- **Rebuilding an `Error` from `e.message` before `Db.constraint`**: On PostgreSQL, `Db.constraint(e)` reads `e.kind` and `e.details`. Calling `error("...: #{e.message}")` strips them and makes `Db.constraint` return `none`. Pass the original `Error`.
- **Putting `Bytes` in an ORM struct**: The JSON codec used by `Orm.schema` and `Orm.decode_row` only supports `Int`, `Float`, `Bool`, and `String`. Read binary columns with `Db.blob(row, "col")` or `Db.optional_blob(row, "col")` inside `Orm.query_as`.
- **Sharing a `Db.Connection` across tasks**: A connection is owned by the task that opened it and closed when that task ends; do not use it concurrently from multiple tasks. Use `DbPool` to share connections across tasks.
- **Importing unused drivers**: Every imported driver module (`pkg/db/sqlite`, `pkg/db/postgres`, `pkg/db/mysql`) triggers building its native C module on first run. Import only the driver(s) you use.
- **Forgetting `Optional` for nullable columns**: A NULL into a non-`Optional` struct field or `Db.int`/`Db.text`/etc. fails. Use `Optional[T]` (or `JSON.Field[T]` when a column may also be omitted from `SELECT`) and `Db.optional_*` for nullable columns.

## References

- [references/orm.md](references/orm.md) — `Orm.schema`, query builder, writes, `JSON.Field`, `Orm.classify`.
- [references/pool.md](references/pool.md) — `DbPool.Options`, timeouts, SQLite writer turn-taking and WAL checkpoints.
- [references/migrations.md](references/migrations.md) — `Migrate.up`, file layout, checksums, MySQL DDL caveat.
- [references/databases.md](references/databases.md) — SQLite, PostgreSQL, and MySQL/MariaDB URLs, types, timeouts, and drivers.
- Full documentation: https://www.agentica-lang.com/agentica-db/
