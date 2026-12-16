class_name PreviewBoot
extends RefCounted
## Lua shims loaded before a project's own scripts in the preview.

## btn() returns a single value through the Godot->Lua bridge, but the shared
## API documents `local dx, dy = btn(player, "left")`. Unpack a Vector2-style
## table into two numbers; pass through untouched when the bridge already
## returns two values. Both arguments are forwarded so btn(player, name)
## keeps working.
const BTN_SHIM := """local _preview_btn = btn
if _preview_btn then
  function btn(a, b)
    local x, y = _preview_btn(a, b)
    if y ~= nil then return x, y end
    if type(x) == "table" and x.x ~= nil then return x.x, x.y end
    return x
  end
end
"""
