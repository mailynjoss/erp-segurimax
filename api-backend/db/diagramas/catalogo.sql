\pset format unaligned
\pset tuples_only on

WITH esq AS (
  SELECT oid, nspname FROM pg_namespace
  WHERE nspname IN ('registry','comun','comercial','clientes','inventario','flota','ordenes','incidentes')
),
tab AS (
  SELECT c.oid, e.nspname AS ns, c.relname AS name, c.relkind
  FROM pg_class c JOIN esq e ON e.oid = c.relnamespace
  WHERE c.relkind IN ('r','p')
),
-- columnas que participan en PK
pk AS (
  SELECT conrelid AS oid, unnest(conkey) AS attnum
  FROM pg_constraint WHERE contype = 'p'
),
-- columnas que participan en cualquier UNIQUE (constraint o índice único, incl. parciales)
uq AS (
  SELECT conrelid AS oid, unnest(conkey) AS attnum
  FROM pg_constraint WHERE contype = 'u'
  UNION
  SELECT i.indrelid, unnest(i.indkey)
  FROM pg_index i WHERE i.indisunique AND NOT i.indisprimary
),
-- columnas que participan en alguna FK saliente
fk AS (
  SELECT conrelid AS oid, unnest(conkey) AS attnum
  FROM pg_constraint WHERE contype = 'f'
),
cols AS (
  SELECT t.oid, t.ns, t.name,
         json_agg(json_build_object(
           'n',  a.attname,
           't',  format_type(a.atttypid, a.atttypmod),
           'nn', a.attnotnull,
           'pk', EXISTS (SELECT 1 FROM pk WHERE pk.oid = t.oid AND pk.attnum = a.attnum),
           'uq', EXISTS (SELECT 1 FROM uq WHERE uq.oid = t.oid AND uq.attnum = a.attnum),
           'fk', EXISTS (SELECT 1 FROM fk WHERE fk.oid = t.oid AND fk.attnum = a.attnum),
           'gen', a.attgenerated <> '',
           'c',  ''
         ) ORDER BY a.attnum) AS cols,
         count(*) AS ncols
  FROM tab t
  JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum > 0 AND NOT a.attisdropped
  GROUP BY t.oid, t.ns, t.name
),
refs AS (
  SELECT json_agg(json_build_object(
           'to',       tn.nspname || '.' || tc.relname,
           'from',     sn.nspname || '.' || sc.relname,
           'toCols',   (SELECT string_agg(att.attname, ',' ORDER BY x.ord)
                        FROM unnest(k.confkey) WITH ORDINALITY AS x(num, ord)
                        JOIN pg_attribute att ON att.attrelid = k.confrelid AND att.attnum = x.num),
           'fromCols', (SELECT string_agg(att.attname, ',' ORDER BY x.ord)
                        FROM unnest(k.conkey) WITH ORDINALITY AS x(num, ord)
                        JOIN pg_attribute att ON att.attrelid = k.conrelid AND att.attnum = x.num)
         ) ORDER BY tn.nspname, tc.relname, sn.nspname, sc.relname) AS j
  FROM pg_constraint k
  JOIN pg_class sc ON sc.oid = k.conrelid
  JOIN pg_namespace sn ON sn.oid = sc.relnamespace
  JOIN pg_class tc ON tc.oid = k.confrelid
  JOIN pg_namespace tn ON tn.oid = tc.relnamespace
  WHERE k.contype = 'f'
    AND sn.nspname IN ('registry','comun','comercial','clientes','inventario','flota','ordenes','incidentes')
)
SELECT json_build_object(
  'tables', (SELECT json_agg(json_build_object(
                      'ns', ns, 'name', name, 'cols', cols, 'ncols', ncols,
                      'part', false, 'note', ''
                    ) ORDER BY ns, name) FROM cols),
  'refs',   (SELECT j FROM refs)
)::text;
