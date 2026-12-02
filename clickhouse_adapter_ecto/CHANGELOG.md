# Changelog

All notable changes to `clickhouse_adapter_ecto` are documented here.

This project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
From 1.0.0, a release with breaking changes bumps the major version, and
those changes are listed under "Breaking changes".

## 1.1.0 - 2026-12-02

### Added

- ALIAS columns can be declared with `add/3`'s `generated:` option:
  `generated: "ALIAS <expression>"`. ecto_sql 3.15 raises
  `unknown option :alias given to add/3` before the adapter sees the
  column, so `alias:` only works on ecto_sql 3.14 and earlier. `generated:`
  works on all versions. ecto_sql checks the options only when a migration
  runs, so migrations that have already run are unaffected. On ecto_sql
  3.15, switch an `alias:` migration to `generated:` if it will run again,
  e.g. when building a fresh (test/CI) database or rolling back past it.
  The generated DDL is identical. Any `generated:` value
  that isn't `ALIAS ...` raises, as does passing both options.

### Bug fixes

- Joins work on Ecto 3.15. Ecto 3.15.0 changed `JoinExpr.on` from a
  `QueryExpr` to a `BooleanExpr`, so every query with a join raised
  `FunctionClauseError` in `Expression.join_expr/3`.

## 1.0.0 - 2026-10-13

### Breaking changes

- `table/2`'s `:engine` option is now used. Up to 0.6.0 it was ignored.
  Migrations that set it change as follows:
  - `engine: "X"` without `options:` creates the table with
    `ENGINE = X ORDER BY ...` instead of `ENGINE = MergeTree ORDER BY ...`.
  - `engine: "X"` with `options:` that leave out `ENGINE` (e.g.
    `options: "ORDER BY id"`) renders `ENGINE = X ORDER BY id`; before, the
    table got no `ENGINE` clause.
  - `engine: "X"` with `options:` that start with `ENGINE` (including
    `table_options/1` output) raises `ArgumentError`; before, `:engine` was
    ignored. Remove one of the two.

  Migrations that have already run are unaffected; the change shows up the
  next time the migration runs against a fresh database.

### Added

- `:database_engine` and `:cluster` repo options for `storage_up/1` and
  `storage_down/1`, so `mix ecto.create` can create a `Replicated` database
  `ON CLUSTER`.
- `:default_table_engine` repo option, the engine for tables whose
  definition sets none (no `:engine`, and no `ENGINE` in `options:`). Set it
  to `"ReplicatedMergeTree"` so `schema_migrations` replicates. It can come
  from config, `Repo.start_link/1` or the repo's `init/2`.
- `:maintenance_database` repo option (default `"default"`) for the
  database the storage functions connect to.
- `:cluster_ddl_timeout` repo option (default `60_000` ms) capping how long
  `ON CLUSTER` storage DDL waits for every host.

### Changed

- `delete_all/2` uses `mutations_sync = 2`, waiting for every replica
  rather than only the receiving server. Behaviour on a single node is
  unchanged. If a replica is down, it logs a warning and returns once the
  live replicas have applied the delete.
- `storage_down/1` drops with `SYNC`.

## 0.6.0 - 2026-09-16

### Added

- Migration DSL support for several ClickHouse-specific features that
  previously required raw `execute/1` SQL:
  - `Ecto.Adapters.ClickHouse.Migration.enum8/1`, `tuple/1`, `variant/1`,
    `aggregate_function/2`, and `simple_aggregate_function/2` -- validated
    builders for `Enum8`, named `Tuple`, `Variant`, `AggregateFunction`, and
    `SimpleAggregateFunction` column types, usable directly in `add/3`
    (including nested, e.g. a `Tuple` field typed `Array(Tuple(...))`).
  - `table_options/1` gains a `:ttl` option, rendered in ClickHouse's clause
    order (`ENGINE`/`PARTITION BY`/`ORDER BY`/`TTL`/`SETTINGS`).
  - `add/3` accepts an `:alias` option to emit ClickHouse `ALIAS` computed
    columns (`<name> <type> ALIAS <expr>`), rejecting the combination of
    `:alias` with `:default` or an explicit `null: true`.
  - `create_materialized_view/2` and `create_view/2` -- thin `CREATE`/`DROP`
    boilerplate helpers for materialized views and plain views. The `SELECT`
    body is always a raw SQL string; `drop_if_exists(table(name))` tears
    down either.

## 0.5.0 - 2026-08-30

### Added

- `field in subquery(inner_query)` support: renders ClickHouse's plain
  non-correlated `x IN (SELECT ...)` directly. Only non-correlated
  subqueries are supported -- like `LATERAL JOIN`, this adapter has no way
  to expose an outer-query alias to an inner query, so a `subquery/1` body
  referencing the outer query's bindings isn't supported.

## 0.4.0 - 2026-08-27

### Added

- `with_cte/3` support in `all/2`: non-recursive common table expressions
  (both the `^existing_query` and `fragment(...)` forms) render onto
  ClickHouse's `WITH name AS (subquery) SELECT ...` clause. Recursive CTEs
  (`recursive_ctes(query, true)`), the Postgres-only `:materialized` option,
  and any `:operation` other than `:all` raise a clear `Ecto.QueryError`
  instead of being silently dropped -- ClickHouse has no `WITH RECURSIVE` or
  `MATERIALIZED`/`NOT MATERIALIZED` CTE modifier, and its `WITH` clause only
  ever takes a `SELECT` subquery.
- `lock: "FINAL"` support (via `from(x in X, lock: "FINAL")` or
  `Ecto.Query.lock(query, "FINAL")`): appends ClickHouse's `FINAL` modifier
  to the queried table, forcing merge-time collapsing of
  `ReplacingMergeTree`/`AggregatingMergeTree` rows at query time for that
  query only. Any other `lock:` value raises, since ClickHouse has no
  row-locking concept.

## 0.3.4 - 2026-08-26

### Changed

- Requires `ch_driver ~> 0.4`, which adds `Tuple(...)` decoding and fixes
  `LowCardinality(Nullable(T))` columns dropping the connection. Both are
  selectable through this adapter (verified via `Repo.query/2` and a schema
  field through `Repo.all/1`), so the constraint moves with them.

## 0.3.3 - 2026-08-26

### Changed

- Requires `ch_driver ~> 0.3`. The `:utc_datetime_usec` migration type
  already generated `DateTime64(6)` DDL, so selecting such a column back
  failed on ch_driver 0.2, which could not decode `DateTime64`. That release
  also fixes silent row mis-splitting on `Array(LowCardinality(...))`
  columns; see ch_driver's changelog.

### Fixed

- Documentation: the Usage section defined a repo and its config but never
  started it, so following it verbatim left the connection pool unstarted
  and every query failing with `could not lookup Ecto repo ... because it
  was not started or it does not exist`. Now shows the `application.ex`
  supervision-tree step, plus the `config :my_app, ecto_repos: [...]` the
  `mix ecto.*` tasks warn about when missing.

## 0.3.2 - 2026-08-03

### Changed

- Trimmed the README for Hex.

## 0.3.1 - 2026-08-01

### Changed

- Requires `ch_driver ~> 0.2`, which fixes `Date` decoding. The adapter's
  `:date` migration column type already exposed that bug.
- Supports a `:settings` option for passing real ClickHouse `SETTINGS`.

## 0.3.0 - 2026-08-01

### Added

- `fragment/1` support.

## 0.2.0 - 2026-08-01

### Added

- A `table_options/1` migration helper for `ENGINE`, `ORDER BY`,
  `PARTITION BY` and `SETTINGS`.
- `RIGHT`, `FULL` and `CROSS` join support.
- A ClickHouse-specific error for `LATERAL` join qualifiers, which
  ClickHouse does not support.

### Changed

- Rewrote the published documentation with real usage examples.

## 0.1.0 - 2026-07-31

Initial release. An `Ecto.Adapters.SQL`-based adapter for ClickHouse,
speaking its native TCP protocol via `ch_driver`.
