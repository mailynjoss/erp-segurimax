\pset format unaligned
\pset tuples_only on
\echo '### CHECK'
SELECT n.nspname||'.'||c.relname||' | '||pg_get_constraintdef(k.oid)
FROM pg_constraint k JOIN pg_class c ON c.oid=k.conrelid JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE k.contype='c' AND n.nspname IN ('registry','comun','comercial','clientes','inventario','flota','ordenes','incidentes')
ORDER BY 1;
\echo '### UNIQUE'
SELECT n.nspname||'.'||c.relname||' | '||regexp_replace(pg_get_indexdef(i.indexrelid),'^.*USING btree ','')
FROM pg_index i JOIN pg_class c ON c.oid=i.indrelid JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE i.indisunique AND NOT i.indisprimary AND n.nspname IN ('registry','comun','comercial','clientes','inventario','flota','ordenes','incidentes')
ORDER BY 1;
\echo '### TRIGGERS'
SELECT n.nspname||'.'||c.relname||' | '||t.tgname||' | '||p.proname
FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace JOIN pg_proc p ON p.oid=t.tgfoid
WHERE NOT t.tgisinternal AND t.tgname<>'set_updated_at' ORDER BY 1;
\echo '### ON DELETE CASCADE'
SELECT n.nspname||'.'||c.relname||' -> '||pg_get_constraintdef(k.oid)
FROM pg_constraint k JOIN pg_class c ON c.oid=k.conrelid JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE k.contype='f' AND k.confdeltype='c' ORDER BY 1;
