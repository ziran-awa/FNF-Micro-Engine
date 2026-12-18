-- Level 2 smoke test: exercises the REAL object-creation APIs during a callback.
--
-- This is the next binary-search step after smoketest.lua (debugPrint only). If dispatching a
-- callback that allocates FlxSprite/FunkinSprite and adds them to the stage freezes the game, the
-- fault lives in the object-creation path (makeLuaSprite/makeGraphic/addLuaSprite/makeLuaText/
-- addLuaText), not in the dispatch plumbing itself.
--
-- To run THIS test in isolation, move smoketest.lua out of scripts/ (or rename it to .bak) so only
-- this file loads, then start a song. With both files present, both run.

function onCreate()
  debugPrint('[SMOKE2] onCreate: creating objects')

  makeGraphic('box', 200, 200, 'FF0000')
  addLuaSprite('box', false)
  debugPrint('[SMOKE2] created + added sprite "box"')

  makeLuaText('label', 'Psych Lua works', 400, 120, 120)
  addLuaText('label', false)
  setTextSize('label', 24)
  setTextColor('label', '00FF00')
  debugPrint('[SMOKE2] created + added text "label"')

  debugPrint('[SMOKE2] objects created + added, no freeze')
end

function onUpdatePost(elapsed)
  -- Intentionally empty: proves dispatching a callback after objects exist still works.
end

function onDestroy()
  removeLuaSprite('box', true)
  removeLuaText('label', true)
  debugPrint('[SMOKE2] onDestroy: removed objects')
end
