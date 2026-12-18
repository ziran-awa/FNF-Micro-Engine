-- Level 3 smoke test: `print` routed through linc_luajit's native trace bridge.
--
-- Lua's `print` is a C function that forwards to a static C++ function pointer which is null
-- unless the engine wires it up, which segfaults the first time a script prints. `print` is also
-- what most Psych mods use for diagnostics, so it has to work.
--
-- Expected on stdout when this passes:
--   [lua:smoketest_print.lua] [SMOKE3] print works
--   [lua:smoketest_print.lua] [SMOKE3] multiple	arguments	42

function onCreate()
  print('[SMOKE3] print works')
  print('[SMOKE3] multiple', 'arguments', 42)
end
