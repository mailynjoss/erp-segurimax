\pset format unaligned
\pset tuples_only on

-- Catálogo completo de serlogin_erp para docs/DDL_DETALLADO.html (db/diagramas/ddl_detallado.js)
SELECT json_build_object(
  'tablas', (
    SELECT json_agg(t ORDER BY t.ns, t.name) FROM (
      SELECT n.nspname AS ns, c.relname AS name, c.relrowsecurity AS rls, c.relforcerowsecurity AS frls,
        (SELECT json_agg(json_build_object(
            'n', a.attname, 't', format_type(a.atttypid, a.atttypmod), 'nn', a.attnotnull,
            'def', pg_get_expr(d.adbin, d.adrelid), 'gen', a.attgenerated::text, 'ident', a.attidentity::text)
          ORDER BY a.attnum)
         FROM pg_attribute a
         LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
         WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped) AS cols,
        (SELECT json_agg(json_build_object('n', k.conname, 'tipo', k.contype::text, 'def', pg_get_constraintdef(k.oid))
          ORDER BY k.contype, k.conname)
         FROM pg_constraint k WHERE k.conrelid = c.oid) AS cons,
        (SELECT json_agg(json_build_object('n', i.indexname, 'def', i.indexdef) ORDER BY i.indexname)
         FROM pg_indexes i WHERE i.schemaname = n.nspname AND i.tablename = c.relname) AS idx,
        (SELECT json_agg(json_build_object('n', g.tgname, 'def', pg_get_triggerdef(g.oid)) ORDER BY g.tgname)
         FROM pg_trigger g WHERE g.tgrelid = c.oid AND NOT g.tgisinternal) AS trg,
        (SELECT json_agg(json_build_object('n', p.policyname, 'cmd', p.cmd, 'roles', p.roles::text,
                                           'using', p.qual, 'check', p.with_check) ORDER BY p.policyname)
         FROM pg_policies p WHERE p.schemaname = n.nspname AND p.tablename = c.relname) AS pol
      FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE c.relkind = 'r'
        AND n.nspname IN ('registry','comun','comercial','clientes','inventario','flota','incidentes')
    ) t),
  'vistas', (
    SELECT json_agg(json_build_object('ns', n.nspname, 'name', c.relname,
             'def', pg_get_viewdef(c.oid, true), 'opts', coalesce(c.reloptions::text, ''))
           ORDER BY n.nspname, c.relname)
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE c.relkind = 'v' AND n.nspname IN ('registry','comun','comercial','clientes','inventario','flota','incidentes')),
  'funciones', (
    SELECT json_agg(json_build_object('ns', n.nspname, 'name', p.proname,
             'args', pg_get_function_identity_arguments(p.oid), 'ret', pg_get_function_result(p.oid),
             'lang', l.lanname, 'secdef', p.prosecdef, 'vol', p.provolatile::text, 'src', p.prosrc,
             'usada_por', (SELECT json_agg(DISTINCT (g.tgrelid::regclass)::text)
                           FROM pg_trigger g WHERE g.tgfoid = p.oid AND NOT g.tgisinternal))
           ORDER BY n.nspname, p.proname)
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace JOIN pg_language l ON l.oid = p.prolang
    WHERE p.prokind = 'f' AND l.lanname IN ('plpgsql','sql')
      AND (n.nspname IN ('app','registry','comun','comercial','clientes','inventario','flota','incidentes')
           OR (n.nspname = 'public' AND p.proname LIKE 'trg\_%'))),
  'generado', to_char(now(), 'YYYY-MM-DD')
);
