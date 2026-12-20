# ORM (`pkg/db/orm`)

`Orm` is a typed layer over `Db`. The functions that reach the database take a `Db.Connection` (including `tx` inside `Db.transaction` or `conn` inside `DbPool.with`).

## Schema and field mapping

- `Orm.schema("users", User.codec)` ties a struct to a table. Default key is `"id"` with `generated: true` (must be `Int`, declare `id: Int = 0` so you can construct values before insert). Override with `.with(primary_key: "code", generated: false)`.
- Run `Orm.check(conn, schema)` once at startup to verify identifiers, field types, key, and that the table has every column (reads no rows).
- Supported field types: `Int`, `Float`, `Bool`, `String`, alone or wrapped in `Optional[T]` or `JSON.Field[T]`.
  - `Bool` accepts SQLite/MySQL `0`/`1` integers.
  - `Float` accepts exact `Int` up to ±2^53; non-finite floats (`NaN`, `Infinity`) fail.
  - On PostgreSQL and MySQL, `numeric`, `decimal`, `date`, `timestamp`, `uuid` and `json` arrive as `Text`: map them to `String` (or cast in SQL).
  - `Bytes` is not supported in structs: read blobs with `Db.blob` / `Db.optional_blob` inside `Orm.query_as`.
- `Optional[T]` maps NULL to `none`, but the column must still be present in the `SELECT`.
- `JSON.Field[T]` distinguishes `Null` from `Absent` (column omitted from `SELECT`; writes leave `Absent` columns untouched so DB defaults or existing values stay).
- Column names match struct fields exactly (case-sensitive); `Orm` quotes identifiers automatically. Alias columns in custom SQL (`select u.name as name`), and never return duplicate column names.

## Reads and query builder

- `Orm.find(conn, schema, Db.Value.Int(id))` -> `Result[Optional[T]]` (`none` when missing; wrong key kind is an error).
- `Orm.query(conn, schema, sql, params)` -> `Result[List[T]]`.
- `Orm.query_as(conn, sql, params) do |row| ... end` -> `Result[List[R]]`. Use `Orm.decode_row(row, T.codec)` inside the block for joins/projections without a table schema, or `Db.blob`/`Db.int`/etc. for individual columns.
- Query builder chains with `|>` (wrap multi-line `|>` chains in parentheses):
  - Start: `Orm.from(schema)`
  - Filter: `Orm.where_eq(q, col, val)` (`Db.Value.Null` emits `IS NULL`), `Orm.where_in(q, col, vals)` (no `Null` items; empty list matches no rows), `Orm.where(q, sql, params)` (constant SQL only)
  - Order/page: `Orm.order_by(q, col)`, `Orm.order_by_desc(q, col)`, `Orm.limit(q, n)`, `Orm.offset(q, n)`
  - Finish: `Orm.all(q, conn)`, `Orm.one(q, conn)` (the first row, also when several match), `Orm.count(q, conn)` (ignores the order, the limit and the offset)
- Invalid column names or value kinds in builder steps are deferred and returned as a `BadRequest` error by the finishing call before any SQL runs, so request-supplied column names are safe in `where_eq`, `where_in`, and `order_by`.

## Writes

- `Orm.insert(conn, schema, value)` -> `Result[T]`: omits a generated key (and `JSON.Field.Absent`), inserts, then reloads the row by key. Wrap in `Db.transaction` when concurrent writers matter.
- `Orm.update(conn, schema, value)` -> `Result[Int]`: updates all non-key fields (`none`/`Null` clears, `Absent` keeps); returns rows changed (0 if missing).
- `Orm.patch(conn, schema, id, changes_json)` -> `Result[Int]`: updates only keys present in a `JSON.Value` object; rejects unknown keys, primary key, or wrong types before SQL runs.
- `Orm.delete(conn, schema, id)` -> `Result[Int]`: deletes by key (`Db.Value` matching key type).
- `Orm.update_all(q, conn, changes_json)` and `Orm.delete_all(q, conn)`: refuse queries with `order_by`/`limit`/`offset` or with no condition. To affect every row intentionally, add `Orm.where(q, "1 = 1", [])`.

## Errors

`Orm.classify(e.message)` returns `Orm.Failure`:
- `BadRequest(msg)` -> caller error (unknown column, wrong type, unknown patch key, unguarded bulk write) -> e.g. HTTP 400
- `Conflict(msg)` -> unique or foreign-key violation (SQLite 19 UNIQUE/FK, PostgreSQL 23505/23503, MySQL 1062/1451/1452; not NOT NULL or CHECK) -> e.g. HTTP 409; call `Db.constraint(e)` on the original `Error` to get the constraint/key name
- `NotDecodable(msg)` -> row does not fit struct (missing column, unexpected NULL, wrong type) -> e.g. HTTP 500
- `Schema(msg)` -> invalid schema definition -> e.g. HTTP 500
- `Database(msg)` -> all other DB or ORM errors -> e.g. HTTP 500

`Orm.kind(f)` and `Orm.message(f)` extract the kind name and log message.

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
  try Db.execute(conn, "create table files (id integer primary key, data blob not null)", [])
  users = Orm.schema("users", User.codec)
  try Orm.check(conn, users)

  ana = try Db.transaction(conn) do |tx|
    Orm.insert(tx, users, User(name: "Ana", age: some(31)))
  end

  changes = try JSON.parse("{\"age\": 32}")
  try Orm.patch(conn, users, Db.Value.Int(ana.id), changes)
  found = try (Orm.from(users)
    |> Orm.where_eq("name", Db.Value.Text("Ana"))
    |> Orm.one(conn))
  puts(found)

  case Orm.insert(conn, users, User(name: "Ana"))
    ok(_) -> puts("inserted")
    error(e) ->
      puts(Orm.kind(Orm.classify(e.message)))
      puts(Db.constraint(e))
  end

  raw = try Bytes.from_list([1, 2, 3])
  try Db.execute(conn, "insert into files (data) values (?)", [Db.Value.Blob(raw)])
  blobs = try Orm.query_as(conn, "select data from files", []) do |row|
    Db.blob(row, "data")
  end

  puts(blobs[0].length)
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
some(User(id: 1, name: "Ana", age: some(32)))
Conflict
some("users.name")
3
done
```
