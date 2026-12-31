## A stress of the PostgreSQL driver for the sanitizer job (tools/sanitize-postgres.sh): four connections with two
## tasks each run statements for a while, with cancels, timeouts, connections that the server or this side ends, tables
## that change under cached statements, and results and parameters over the caps of a short call. A statement may fail,
## but an answer must be the one of its own statement, a statement that has to fail must not succeed, and a connection
## that is still up must work. The seed repeats the choices of each task, not their interleaving.
##
## Usage: agentica [--seed N] tools/postgres_stress.agc URL [MILLISECONDS] [TLS_URL]

import Db from "../db"
import Postgres from "../postgres"

private

SLOTS = 4
WORKERS = 2
OPERATIONS = 25
DEFAULT_MS = 30_000
# The slots have this long after the end of the stress before they count as stuck.
STUCK_MS = 60_000
SETTINGS = "statement_cache=8&batch_rows=50&batch_bytes=4096&timeout_ms=2000&options=-c%20client_min_messages%3Derror"
# The failures of libpq itself have no SQLSTATE; the others are told apart by it.
CODE_LENGTH = 20
CLOSED_CRASH = "RUNTIME-NATIVE-CLOSED"
CONTROLS = ["begin", "commit", "rollback", "deallocate all", "discard all", "listen stress", "notify stress, 'x'"]
MUST_FAIL = [
  "select 10 / (v - 400) as y from generate_series(1, 500) v",
  "select 1 as a, 2 as a",
  "copy (select generate_series(1, 5000)) to stdout",
  "copy stress_rows from stdin",
  "insert into stress_rows values (0, 'taken')",
  "/* nothing */",
]
LEFT_RUNNING = [
  "select pg_sleep(0.2)::text as v",
  "select v, repeat('z', 200) as s from generate_series(1, 20000) v",
  "select repeat('w', 3000000) as s",
  "insert into stress_rows (token) select 'left' from generate_series(1, 200)",
]

enum Outcome
  Right
  Refused(String)
  Wrong(String)
end

struct Slot
  name: String
  url: String
  admin: Db.Connection
  deadline: Int
end

struct Worker
  slot: Slot
  conn: Db.Connection
end

struct Tally
  right: Int = 0
  rounds: Int = 0
  refused: Map[String, Int] = {}
  wrong: List[String] = []
end

def main() -> Void
  args = System.args()
  if args.empty?
    IO.warn("usage: agentica [--seed N] tools/postgres_stress.agc URL [MILLISECONDS] [TLS_URL]")
    System.exit(2)
  end

  duration = DEFAULT_MS
  if args.size > 1
    duration = args[1].to_i!
  end

  puts("stress of #{duration} ms, seed #{Random.seed()}")
  case stress(args, duration)
    ok(tally) -> report(tally)
    error(e) ->
      IO.warn("stress: #{e.message}")
      System.exit(1)
  end
end

def report(tally: Tally) -> Void
  puts("#{tally.rounds} connections, #{tally.right} right answers, failures by code:")
  for code in tally.refused.keys
    puts("  #{tally.refused[code]} #{code}")
  end

  for wrong in tally.wrong
    IO.warn("WRONG: #{wrong}")
  end

  if not tally.wrong.empty? or tally.right == 0
    System.exit(1)
  end
end

def stress(args: List[String], duration: Int) -> Result[Tally]
  admin = try Db.open(args[0], [Postgres.driver()])
  try prepare(admin)
  deadline = Time.monotonic_ms() + duration
  tasks: List[Task[Result[Tally]]] = []
  for number in 1..SLOTS
    # Half of the connections use TLS, when the server has it.
    base = args[0]
    if args.size > 2 and number % 2 == 0
      base = args[2]
    end

    name = "stress_#{number}"
    slot = Slot(name: name, url: "#{base}&#{SETTINGS}&application_name=#{name}", admin: admin, deadline: deadline)
    tasks = tasks.push(Task.spawn(&run_slot, slot))
  end

  total = Tally()
  for task in tasks
    case Task.await(task, duration + STUCK_MS)
      Await.Done(done) -> total = merge(total, try done)
      Await.TimedOut -> return error("a connection is stuck")
    end
  end

  try Db.execute(admin, "drop table stress_rows, stress_wide", [])
  Db.close(admin)
  ok(total)
end

def prepare(admin: Db.Connection) -> Result[Void]
  statements = [
    "set client_min_messages = warning",
    "set lock_timeout = '100ms'",
    "drop table if exists stress_rows, stress_wide",
    "create table stress_rows (id serial primary key, token text)",
    "insert into stress_rows values (0, 'first')",
    "create table stress_wide (id integer, extra integer)",
    "insert into stress_wide select v, v from generate_series(1, 200) v",
  ]

  for sql in statements
    try Db.execute(admin, sql, [])
  end

  ok()
end

# One connection after the other: two tasks share it, then it must still work or be known as lost.
def run_slot(slot: Slot) -> Result[Tally]
  tally = Tally()
  while Time.monotonic_ms() < slot.deadline
    conn = try Db.open(slot.url, [Postgres.driver()])
    workers: List[Task[Result[Tally]]] = []
    for _ in 1..WORKERS
      workers = workers.push(Task.spawn(&work, Worker(slot: slot, conn: conn)))
    end

    if Random.int(1, 10) == 1
      Task.sleep(Random.int(0, 50))
      Db.close(conn)
    end

    for worker in workers
      case Task.await(worker)
        ok(done) -> tally = merge(tally, done)
        error(crash) -> tally = count(tally, crashed(crash.message))
      end
    end

    tally = count(tally, still_works(conn))
    tally = tally.with(rounds: tally.rounds + 1)
    Db.close(conn)
  end

  ok(tally)
end

# A close from another task can come between the check of the driver and its next call, which then ends the task.
def crashed(message: String) -> Outcome
  return Outcome.Refused(CLOSED_CRASH) if message.include?(CLOSED_CRASH)

  Outcome.Wrong(message)
end

def still_works(conn: Db.Connection) -> Outcome
  return Outcome.Right if not Db.connected?(conn)

  _ = Db.execute(conn, "rollback", [])
  outcome = echo(conn)
  case outcome
    Outcome.Refused(message) ->
      # A cancel that a task left behind may still come (57014).
      return outcome if not Db.connected?(conn) or message.start_with?("postgres error 57014")

      Outcome.Wrong("a connection that is up does not work: #{message}")
    Outcome.Right -> outcome
    Outcome.Wrong(_) -> outcome
  end
end

def work(worker: Worker) -> Result[Tally]
  tally = Tally()
  for _ in 1..OPERATIONS
    tally = count(tally, operate(worker))
    break if not Db.connected?(worker.conn)
  end

  ok(tally)
end

def operate(worker: Worker) -> Outcome
  conn = worker.conn
  case Random.int(1, 14)
    1 -> many_rows(conn)
    2 -> big_row(conn)
    3 -> big_parameter(conn)
    4 -> cancelled(conn)
    5 -> cancelled(conn)
    6 -> answered(Db.query(conn, "select pg_sleep(0.05)::text as v", [], Random.int(1, 60)))
    7 -> executed(conn, pick(CONTROLS))
    8 -> executed(conn, "insert into stress_rows (token) values ('mine')")
    9 -> answered(Db.query(conn, "select * from stress_wide", []))
    10 -> alter(worker)
    11 -> must_fail(conn)
    12 -> look(worker)
    _ -> echo(conn)
  end
end

def echo(conn: Db.Connection) -> Outcome
  token = Random.int(0, 2_000_000_000)
  # More texts than the cache holds, so that it lets statements go.
  key = Random.int(1, 20)
  case Db.query(conn, "select ?::bigint as v, #{key} as k", [Db.Value.Int(token)])
    error(e) -> Outcome.Refused(e.message)
    ok(rows) -> expect(rows == [{"v": Db.Value.Int(token), "k": Db.Value.Int(key)}], "echo #{token} gave #{rows}")
  end
end

def many_rows(conn: Db.Connection) -> Outcome
  wanted = Random.int(1, 3_000)
  sql = "select v, repeat('x', 90) as s from generate_series(1, ?::integer) v"
  case Db.query(conn, sql, [Db.Value.Int(wanted)])
    error(e) -> Outcome.Refused(e.message)
    ok(rows) ->
      right = rows.size == wanted and rows[wanted - 1]["v"] == Db.Value.Int(wanted)
      expect(right, "#{wanted} rows gave #{rows.size}")
  end
end

def big_row(conn: Db.Connection) -> Outcome
  size = Random.int(200_000, 600_000)
  text_of_size(Db.query(conn, "select repeat('y', ?::integer) as s", [Db.Value.Int(size)]), size)
end

def big_parameter(conn: Db.Connection) -> Outcome
  size = Random.int(200_000, 600_000)
  text = List.repeat("p", size).join("")
  text_of_size(Db.query(conn, "select ?::text as s", [Db.Value.Text(text)]), size)
end

def text_of_size(found: Result[List[Db.Row]], size: Int) -> Outcome
  case found
    error(e) -> Outcome.Refused(e.message)
    ok(rows) ->
      case Db.text(rows[0], "s")
        ok(text) -> expect(text.bytesize == size, "a text of #{size} bytes gave #{text.bytesize}")
        error(e) -> Outcome.Wrong(e.message)
      end
  end
end

# A task is cancelled in the middle of its statement, which stays on the connection for the next one.
def cancelled(conn: Db.Connection) -> Outcome
  task = Task.spawn do leave_running(conn) end
  Task.sleep(Random.int(0, 20))
  Task.cancel(task)
  _ = Task.await(task)
  Outcome.Right
end

def leave_running(conn: Db.Connection) -> Result[Int]
  return Db.execute(conn, pick(LEFT_RUNNING), []) if Random.int(1, 4) > 1

  text = List.repeat("q", 1_000_000).join("")
  Db.execute(conn, "insert into stress_rows (token) select left(?::text, 5)", [Db.Value.Text(text)])
end

def alter(worker: Worker) -> Outcome
  conn = worker.slot.admin
  if Random.int(1, 3) == 1
    conn = worker.conn
  end

  change = "drop column if exists extra"
  if Random.int(1, 2) == 1
    change = "add column if not exists extra integer default 7"
  end

  executed(conn, "alter table stress_wide #{change}")
end

def must_fail(conn: Db.Connection) -> Outcome
  sql = pick(MUST_FAIL)
  case Db.query(conn, sql, [])
    error(e) -> Outcome.Refused(e.message)
    ok(rows) -> Outcome.Wrong("#{sql} gave #{rows.size} rows")
  end
end

# What a pool asks of a connection, and now and then the end of the session from the server's side.
def look(worker: Worker) -> Outcome
  _ = Db.in_transaction?(worker.conn)
  _ = Db.statement_cache(worker.conn)
  return Outcome.Right if Random.int(1, 6) > 1

  sql = "select pg_terminate_backend(pid) as done from pg_stat_activity where application_name = ?"
  answered(Db.query(worker.slot.admin, sql, [Db.Value.Text(worker.slot.name)]))
end

def executed(conn: Db.Connection, sql: String) -> Outcome
  case Db.execute(conn, sql, [])
    ok(_) -> Outcome.Right
    error(e) -> Outcome.Refused(e.message)
  end
end

def answered(found: Result[List[Db.Row]]) -> Outcome
  case found
    ok(_) -> Outcome.Right
    error(e) -> Outcome.Refused(e.message)
  end
end

def expect(right: Bool, wrong: String) -> Outcome
  return Outcome.Right if right

  Outcome.Wrong(wrong.slice(0, 300))
end

def pick(texts: List[String]) -> String = texts[Random.int(0, texts.size - 1)]

def count(tally: Tally, outcome: Outcome) -> Tally
  case outcome
    Outcome.Right -> tally.with(right: tally.right + 1)
    Outcome.Wrong(what) -> tally.with(wrong: tally.wrong.push(what))
    Outcome.Refused(message) ->
      code = message.split("\n")[0]
      if message.start_with?("postgres error ") and not message.start_with?("postgres error: ")
        code = message.slice(0, CODE_LENGTH)
      end

      tally.with(refused: tally.refused.put(code, tally.refused.get(code, 0) + 1))
  end
end

def merge(left: Tally, right: Tally) -> Tally
  refused = left.refused
  for code in right.refused.keys
    refused = refused.put(code, refused.get(code, 0) + right.refused[code])
  end

  Tally(
    right: left.right + right.right,
    rounds: left.rounds + right.rounds,
    refused: refused,
    wrong: left.wrong.concat(right.wrong),
  )
end
