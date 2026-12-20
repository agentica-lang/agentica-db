import Db from "../db"
import Mysql from "../mysql"
import Postgres from "../postgres"
import PostgresStatement from "../postgres/statement"
import Sqlite from "../sqlite"

private

def main() -> Void
  Test.run([
    Test.test("rollback text in a duplicate value cannot hide the key") do
      message = "mysql error 1062: Duplicate entry '; rollback failed: x' for key 'users.email'"
      return Test.eq(constraint_of(message), some("users.email"))
    end,
    Test.test("rollback text in a duplicate value cannot substitute another key") do
      value = "x' for key 'other_key'; rollback failed: "
      message = "mysql error 1062: Duplicate entry '#{value}' for key 'users.email'"
      return Test.eq(constraint_of(message), some("users.email"))
    end,
    Test.test("SQLite NOT NULL always reports the column even when it resembles an index") do
      message = "sqlite error 19: NOT NULL constraint failed: index 'x.y'"
      return Test.eq(constraint_of(message), some("index 'x.y'"))
    end,
    Test.test("a PostgreSQL diagnostic keeps the name separate from the server message") do
      message = "postgres error 23505: clé dupliquée"
      result: Result[Void] = PostgresStatement.failure(message, "a.b")
      case result
        error(e) ->
          try Test.eq(e.message, message)
          return Test.eq(Db.constraint(e), some("a.b"))
        ok(_) -> return error("expected a failure")
      end
    end,
    Test.test("constraint reads the reported key even when the duplicate value mentions a key") do
      duplicate = "mysql error 1062: Duplicate entry 'a' for key 'b' for key 'users.email'"
      try Test.eq(constraint_of(duplicate), some("users.email"))
      for code in [1451, 1452]
        message = "mysql error #{code}: foreign key constraint fails (t, CONSTRAINT `parent` FOREIGN KEY (id))"
        try Test.eq(constraint_of(message), some("parent"))
      end

      try Test.eq(constraint_of("postgres error 23505: duplicate key"), none)
      return Test.eq(constraint_of("sqlite error 19: FOREIGN KEY constraint failed"), none)
    end,
    Test.test("column readers distinguish missing, NULL and wrong types") do
      row = {"id": Db.Value.Int(2), "name": Db.Value.Null}
      try Test.eq(Db.int(row, "id"), ok(2))
      try Test.eq(Db.optional_text(row, "name"), ok(none))
      try Test.eq(Db.text(row, "name"), error("db error: name: NULL"))
      try Test.eq(Db.optional_int(row, "age"), error("db error: age: missing column"))
      return Test.eq(Db.optional_bool(row, "id"), error("db error: id: expected Bool"))
    end,
    Test.test("column readers accept boolean integers and exact floats") do
      row = {"flag": Db.Value.Int(1), "big": Db.Value.Int(9007199254740993)}
      try Test.eq(Db.bool(row, "flag"), ok(true))
      try Test.eq(Db.optional_float(row, "flag"), ok(some(1.0)))
      return Test.eq(Db.float(row, "big"), error("db error: big: expected Float"))
    end,
    Test.test("the failures of a statement that ran over its time are timeouts, and no other") do
      try Test.eq(Db.timeout?("sqlite error 9: interrupted"), true)
      try Test.eq(Db.timeout?("sqlite error 9: interrupted; rollback failed: sqlite error 1: no transaction"), true)
      try Test.eq(Db.timeout?("postgres error 57014: canceling statement due to statement timeout"), true)
      try Test.eq(
        Db.timeout?("mysql error 3024: Query execution was interrupted, maximum statement execution time"),
        true,
      )

      try Test.eq(Db.timeout?("mysql error 1969: Query execution was interrupted (max_statement_time exceeded)"), true)
      try Test.eq(Db.timeout?("sqlite error 5: database is locked"), false)
      try Test.eq(Db.timeout?("postgres error 40001: could not serialize access"), false)
      try Test.eq(Db.timeout?("mysql error 2013: Lost connection to server during query"), false)
      return Test.eq(Db.timeout?("db error: unsupported database url scheme ftp"), false)
    end,
    Test.test("each scheme of a driver of the package names that driver when the driver was not passed") do
      drivers = {
        "Sqlite.driver()": Sqlite.driver(),
        "Postgres.driver()": Postgres.driver(),
        "Mysql.driver()": Mysql.driver(),
      }

      return Test.eq(drivers.keys.flat_map do |name| unnamed(name, drivers[name]) end, [])
    end,
  ])
end

# The schemes of `driver` whose url, opened with no driver, fails without naming it.
def unnamed(name: String, driver: Db.Driver) -> List[String]
  driver.schemes.select do |prefix|
    case Db.open("#{prefix}x", [])
      ok(_) -> true
      error(e) -> not e.message.include?("pass #{name} to")
    end
  end
end

def constraint_of(message: String) -> Optional[String]
  result: Result[Void] = error(message)
  case result
    error(e) -> Db.constraint(e)
    ok(_) -> none
  end
end
