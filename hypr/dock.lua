-- Hyprland settings the dock needs, installed as ~/.config/hypr/dock.lua and
-- pulled in from hyprland.lua with `pcall(require, "hypr.dock")`.
--
-- Blur behind the dock (animated.dock, layer namespace
-- "omarchy-animated-dock").
--
-- This follows Omarchy's own "Glassy" toggles (default/hypr/toggles/
-- dock-glassy.lua and bar-glassy.lua): a layer rule opts the dock's surface
-- into blur, and Omarchy's shared glass settings turn Hyprland's blur on with
-- the same look the Glassy bar and windows use. It changes nothing about how
-- your windows are blurred, and on a software-rendered session (where blur
-- costs every frame on the CPU) the shared settings leave blur off, exactly
-- as they do for the Glassy bar.
--
-- To drop the blur again, remove the require line from hyprland.lua (or
-- delete this file) and reload Hyprland.

-- Omarchy's shared frosted-glass blur settings. Wrapped in pcall so an older
-- Omarchy without default/hypr/glass.lua still gets the layer rule below;
-- there, blur follows whatever decoration.blur your own config sets.
local ok, glass = pcall(require, "default.hypr.glass")
if ok and type(glass) == "function" then
  pcall(glass)
end

-- `match` is a table keyed by property, and the namespace is a regex:
-- anchored so the dock's invisible edge hotspot
-- ("omarchy-animated-dock-hotspot") is not blurred too. ignore_alpha keeps
-- the blur off the fully transparent parts of the dock's surface (the label
-- band and the room around the card), so only the card itself is frosted.
hl.layer_rule({
  match = { namespace = "^omarchy-animated-dock$" },
  blur = true,
  ignore_alpha = 0.1,
})
