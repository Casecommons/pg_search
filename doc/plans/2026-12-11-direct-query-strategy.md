# Opt-in direct query strategy for base-table search scopes

Allow a `pg_search_scope` to opt into `query_strategy: :direct` when searching
columns on the model's own table, keeping `:subquery` as the default.

## Contract

- Validate `query_strategy` in `PgSearch::Configuration`, accepting `:subquery`
  (default) and `:direct`.
- For `:direct` scopes without `associated_against`, put the match in `WHERE`
  (grouped when combining multiple features) and the rank expression in
  `ORDER BY`, keeping the existing tie-breaker. Leave `SELECT` alone unless
  `.with_pg_search_rank` is called.
- Preserve the first search's rank across chained scopes, including mixed
  `:direct` and `:subquery` chains.
- Keep `associated_against` scopes on the `:subquery` path.
- Do not add a global setting, chainable strategy override, CTE, or block API.

## Tasks

- [x] **Configuration and direct scope execution:** add `query_strategy:` option
  validation, direct `WHERE`/`ORDER BY` execution, parameterized
  `WithPgSearchRank`, and grouped multi-feature `OR` conditions.
- [ ] **Integration coverage:** run base-table integration specs in both
  `:subquery` and `:direct` modes and add dedicated specs for direct SQL shape,
  `select`/`pluck`/`count`, explicit rank, mixed chaining, scope arity, custom
  `FROM`, association fallback, multi-feature tenant filtering, and the
  documented `unscope(:where)` and rank-table differences.
- [ ] **Documentation and local plan verification:** document
  `query_strategy: :direct` and its opt-in trade-offs in `README.md` and
  `CHANGELOG.md`, verify `EXPLAIN (ANALYZE, BUFFERS)` locally on PostgreSQL 17,
  and run the full suite and Standard across supported Active Record lines.
