## The values that cross the database boundary: query parameters and result columns.

## One SQL value. An adapter turns each variant into the native type of its database.
enum Value
  Null
  Int(Int)
  Float(Float)
  Text(String)
  Blob(Bytes)
  Bool(Bool)
end

## One result row: column name to value, in column order. The adapters refuse a result with a repeated column
## name, so each name appears once.
type Row = Map[String, Value]

def boolean?(n: Int) -> Bool = n == 0 or n == 1

def exact?(n: Int) -> Bool = n >= 0 - MAX_EXACT and n <= MAX_EXACT

private

MAX_EXACT = 9007199254740992
