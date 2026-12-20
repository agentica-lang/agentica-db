# Connection pool (`pkg/db/db_pool`)

Start one `DbPool` in a long-lived task (`main`) and pass `pool` to request/worker tasks. Do not share a single `Db.Connection` across tasks.

## Lifecycle

- `DbPool.start(DbPool.Options(url: ..., drivers: [...])) -> Result[DbPool.Pool]`: opens `size` connections up front (unless `lazy: true`), failing fast on a bad URL or unreachable server.
- `DbPool.with(pool) do |conn| ... end -> Result[R]`: borrows one `Db.Connection` for the block (`Db`, `Orm`, `Migrate`, and `Db.transaction` all work on `conn`), then returns it. Never keep or use `conn` after the block ends.
- `DbPool.close(pool, drain_ms) -> Void`: stops accepting callers, waits up to `drain_ms` for running blocks to finish, cancels any remaining blocks (when `lease_ms > 0`), closes connections, and stops the SQLite checkpointer.

## Options (`DbPool.Options`)

- `url`, `drivers`: same as `Db.open` (URL `timeout_ms` applies to every pooled connection).
- `size` (default `0`): `0` picks `4` for SQLite file, `1` for private in-memory SQLite, `10` for PostgreSQL/MySQL. Private in-memory SQLite (`sqlite::memory:`, `sqlite:file::memory:`, `mode=memory`) rejects `size + max_overflow > 1`; use `sqlite:file:app?mode=memory&cache=shared` for multiple connections to one in-memory DB.
- `max_overflow` (`0`), `overflow_idle_ms` (`1_000`): extra connections opened under spikes and closed when idle.
- `checkout_ms` (`5_000`): max wait for a free connection (`pool.timeout.checkout`).
- `lease_ms` (`30_000`): max block duration (`pool.timeout.lease`). Set URL `timeout_ms` below `lease_ms` so slow statements fail cleanly and keep the connection (MySQL limits only a `SELECT` this way; another statement can lose it). `lease_ms: 0` runs in the caller with no limit or cancellation.
- `max_waiting` (`1_000`): max queued callers (`pool.full`); `0` rejects immediately when busy.
- `health_ms` (`5_000`): idle ping interval (`Db.healthy?`). `max_age_ms` (`0`) and `idle_ms` (`0`, requires `lazy: true`) require `health_ms > 0`.
- `checkpoint_frames` (`1_000`), `checkpoint_ms` (`1_000`), `checkpoint_cap` (`0` = `4 * checkpoint_frames`): SQLite WAL background checkpointer (ignored by other databases; `checkpoint_frames: 0` leaves checkpoints to SQLite).

## Check-in, errors, and SQLite behavior

- Uncommitted transactions left open by a block are rolled back on check-in. Other session state (`SET`, temp tables, advisory locks) is NOT reset—clean it up yourself.
- A block that crashes, times out (`lease_ms`), is cancelled, or loses/closes `conn` causes the pool to interrupt (where supported), close, and replace that connection.
- `DbPool.timeout?(e.message)` is `true` for checkout timeouts, lease timeouts, and statement `timeout_ms` failures. Pool errors also set `e.kind` (`pool.timeout.checkout`, `pool.timeout.lease`, `pool.full`, `pool.closed`).
- **SQLite writer queue**: pooled SQLite connections take turns FIFO at `Db.transaction` (waiting up to `busy_timeout`, capped at `lease_ms / 2` unless `lease_ms` is 0). Never check out a second pooled connection to start a transaction inside an active transaction—it will wait on its own turn and fail with `database is locked`.
- **SQLite WAL checkpointer**: on the native driver in WAL mode, a background task runs `PASSIVE` checkpoints so commits stay short.

```agentica
import Db from "pkg/db/db"
import DbPool from "pkg/db/db_pool"
import Orm from "pkg/db/orm"
import Sqlite from "pkg/db/sqlite"

struct Item
  id: Int = 0
  name: String
end

def main() -> Void
  items = Orm.schema("items", Item.codec)
  pool = DbPool.start(DbPool.Options(url: "sqlite::memory:", drivers: [Sqlite.driver()])).unwrap!
  setup = DbPool.with(pool) do |conn|
    try Db.execute(conn, "create table items (id integer primary key, name text not null)", [])
    try Orm.insert(conn, items, Item(name: "pen"))
    ok()
  end

  setup.unwrap!
  found = DbPool.with(pool) do |conn| Orm.find(conn, items, Db.Value.Int(1)) end
  puts(found.unwrap!)
  DbPool.close(pool, 1_000)
end
```

```output
some(Item(id: 1, name: "pen"))
```
