WITH schemas AS (
    SELECT schema_name
    FROM information_schema.schemata
    WHERE schema_name IN ('registry','comun','comercial','clientes','inventario','flota','incidentes')
),
tables AS (
    SELECT
        t.table_schema   AS schema_name,
        t.table_name,
        obj_description(
            (quote_ident(t.table_schema) || '.' || quote_ident(t.table_name))::regclass, 'pg_class'
        ) AS table_comment
    FROM information_schema.tables t
    WHERE t.table_schema IN ('registry','comun','comercial','clientes','inventario','flota','incidentes')
      AND t.table_type = 'BASE TABLE'
),
cols AS (
    SELECT
        c.table_schema,
        c.table_name,
        c.column_name,
        c.ordinal_position,
        c.data_type,
        c.character_maximum_length,
        c.numeric_precision,
        c.numeric_scale,
        c.is_nullable,
        c.column_default,
        col_description(
            (quote_ident(c.table_schema) || '.' || quote_ident(c.table_name))::regclass,
            c.ordinal_position
        ) AS col_comment
    FROM information_schema.columns c
    WHERE c.table_schema IN ('registry','comun','comercial','clientes','inventario','flota','incidentes')
),
pk AS (
    SELECT
        kcu.table_schema,
        kcu.table_name,
        kcu.column_name
    FROM information_schema.table_constraints tc
    JOIN information_schema.key_column_usage kcu
        ON tc.constraint_name = kcu.constraint_name
       AND tc.table_schema    = kcu.table_schema
    WHERE tc.constraint_type = 'PRIMARY KEY'
      AND tc.table_schema IN ('registry','comun','comercial','clientes','inventario','flota','incidentes')
),
fk AS (
    SELECT
        kcu.table_schema,
        kcu.table_name,
        kcu.column_name,
        ccu.table_schema  AS ref_schema,
        ccu.table_name    AS ref_table,
        ccu.column_name   AS ref_column,
        tc.constraint_name
    FROM information_schema.table_constraints tc
    JOIN information_schema.key_column_usage kcu
        ON tc.constraint_name = kcu.constraint_name
       AND tc.table_schema    = kcu.table_schema
    JOIN information_schema.constraint_column_usage ccu
        ON tc.constraint_name = ccu.constraint_name
    WHERE tc.constraint_type = 'FOREIGN KEY'
      AND tc.table_schema IN ('registry','comun','comercial','clientes','inventario','flota','incidentes')
)
SELECT json_build_object(
    'schemas', (
        SELECT json_agg(DISTINCT s.schema_name ORDER BY s.schema_name)
        FROM schemas s
    ),
    'tables', (
        SELECT json_agg(
            json_build_object(
                'schema',   t.schema_name,
                'name',     t.table_name,
                'comment',  t.table_comment,
                'columns', (
                    SELECT json_agg(
                        json_build_object(
                            'name',      c.column_name,
                            'type',      c.data_type,
                            'nullable',  c.is_nullable = 'YES',
                            'default',   c.column_default,
                            'pk',        (pk.column_name IS NOT NULL),
                            'comment',   c.col_comment
                        ) ORDER BY c.ordinal_position
                    )
                    FROM cols c
                    LEFT JOIN pk ON pk.table_schema = c.table_schema
                                AND pk.table_name   = c.table_name
                                AND pk.column_name  = c.column_name
                    WHERE c.table_schema = t.schema_name
                      AND c.table_name   = t.table_name
                )
            ) ORDER BY t.schema_name, t.table_name
        )
        FROM tables t
    ),
    'foreign_keys', (
        SELECT json_agg(
            json_build_object(
                'from_schema',  fk.table_schema,
                'from_table',   fk.table_name,
                'from_column',  fk.column_name,
                'to_schema',    fk.ref_schema,
                'to_table',     fk.ref_table,
                'to_column',    fk.ref_column,
                'name',         fk.constraint_name
            )
        )
        FROM fk
    )
) AS schema_json;
