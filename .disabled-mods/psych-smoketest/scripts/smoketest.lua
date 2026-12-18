-- Minimal smoke test for the Psych Lua callback dispatch path.
--
-- Uses ONLY debugPrint (which writes to stdout, never touching the game's object model) so it
-- exercises callback dispatch in isolation. This is the first, safest test when hunting the
-- old "dispatching a callback freezes the game" bug: if the game survives and you see the
-- [SMOKE] lines on stdout, the freeze is gone.
--
-- When CALLBACKS_ENABLED is on:
--   onCreate      -> fires once at song load
--   onUpdate      -> fires every frame (throttled log)
--   onUpdatePost  -> fires every frame (no-op, still exercises dispatch)
--   onDestroy     -> fires when the song state is torn down

local frames = 0

function onCreate()
  debugPrint('[SMOKE] onCreate ran without freezing')
end

function onUpdate(elapsed)
  frames = frames + 1
  if frames % 120 == 0 then
    debugPrint('[SMOKE] onUpdate frame ' .. frames)
  end
end

function onUpdatePost(elapsed)
  -- No-op on purpose: even dispatching an empty callback proves the path is alive.
end

function onDestroy()
  debugPrint('[SMOKE] onDestroy ran')
end
