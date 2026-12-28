#!/bin/bash
#
# Behaviour tests for bin/omarchy-dock-config.
#
# The configurator is the single writer of ~/.config/omarchy/shell.json — a
# file the whole shell reads — and every path here is a read-modify-write of a
# file something else may be reading. So these run against a throwaway HOME
# with a synthetic shell.json and assert on the result: the right keys change,
# everything else is untouched, the file stays valid JSON, its permissions
# survive, and a rejected input changes nothing at all.
#
# Usage: ./tests/config-test.sh        (also run by CI)

set -uo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -- "$HERE/.." && pwd)"
CONFIG="$REPO/bin/omarchy-dock-config"

command -v jq >/dev/null 2>&1 || {
  echo "jq is required to run these tests" >&2
  exit 1
}

PASS=0
FAIL=0

pass() {
  PASS=$((PASS + 1))
  printf '  \033[32mok\033[0m   %s\n' "$1"
}

fail() {
  FAIL=$((FAIL + 1))
  printf '  \033[31mFAIL\033[0m %s\n' "$1"
  [[ -n ${2:-} ]] && printf '       %s\n' "$2"
}

check() {
  local name=$1 expected=$2 actual=$3
  if [[ $expected == "$actual" ]]; then
    pass "$name"
  else
    fail "$name" "expected [$expected], got [$actual]"
  fi
}

cfg() { HOME="$SANDBOX" "$CONFIG" "$@" 2>&1; }
cfg_rc() {
  HOME="$SANDBOX" "$CONFIG" "$@" >/dev/null 2>&1
  echo $?
}
cfgfile() { echo "$SANDBOX/.config/omarchy/shell.json"; }

# The dock entry as one line of compact JSON.
entry() { jq -c '(.plugins[] | select(.id == "animated.dock"))' "$(cfgfile)"; }
# A field of the dock entry: field '.items | length'
field() { entry | jq -cr "$1"; }
# The whole document, canonicalised so reformatting is not a difference.
whole() { jq -cS . "$(cfgfile)"; }

# A fresh sandbox holding a given shell.json body.
sandbox() {
  SANDBOX=$(mktemp -d)
  mkdir -p "$SANDBOX/.config/omarchy"
  printf '%s' "$1" >"$(cfgfile)"
  chmod 644 "$(cfgfile)"
}

# An unrelated plugin is in the fixture on purpose: every write must leave the
# rest of shell.json exactly as it found it.
BASE='{"bar":{"id":"omarchy.bar"},"plugins":[{"id":"other.plugin"},{"id":"animated.dock","iconSize":44,"items":[{"desktop":"kitty"},{"spacer":true},{"showApps":true}]}]}'
BASE_CANON=$(jq -cS . <<<"$BASE")

echo "omarchy-dock-config"
echo

# ------------------------------------------------------------------ items
echo "items"
# An appId with no desktop entry anywhere pins as a match-only item, which is
# the same shape on every machine — a real appId would resolve to a desktop
# entry and change the expectation with the host's installed software.
sandbox "$BASE"
cfg pin org.example.NotARealApp >/dev/null
check "pin appends a match-only item" '{"appId":"org.example.NotARealApp","label":"org.example.NotARealApp"}' "$(field '.items[3]')"
check "pin keeps the rest" 4 "$(field '.items | length')"

cfg pin org.example.NotARealApp >/dev/null
check "pin is idempotent" 4 "$(field '.items | length')"

sandbox "$BASE"
cfg pin org.example.OtherApp 1 >/dev/null
check "pin at an index" '{"appId":"org.example.OtherApp","label":"org.example.OtherApp"}' "$(field '.items[1]')"

# Desktop entries are looked up in every XDG data dir, so an app installed
# somewhere other than ~/.local/share or /usr/share (Flatpak, Snap, Nix) pins
# with its launcher instead of as a match-only item.
sandbox "$BASE"
xdg_extra="$SANDBOX/flatpak/exports/share"
mkdir -p "$xdg_extra/applications"
printf '[Desktop Entry]\nName=Fake\nExec=true\n' >"$xdg_extra/applications/org.example.FlatApp.desktop"
printf '[Desktop Entry]\nName=Wm\nExec=true\nStartupWMClass=wmXClass\n' >"$xdg_extra/applications/org.example.WmApp.desktop"
xdg_cfg() { HOME="$SANDBOX" XDG_DATA_HOME="$SANDBOX/.local/share" XDG_DATA_DIRS="$xdg_extra:/usr/share" "$CONFIG" "$@" 2>&1; }
xdg_cfg pin org.example.FlatApp >/dev/null
check "pin finds an entry in XDG_DATA_DIRS" '{"desktop":"org.example.FlatApp"}' "$(field '.items[3]')"
# The appId is a literal, not a regex: "wm.Class" must not match "wmXClass".
xdg_cfg pin wm.Class >/dev/null
check "StartupWMClass match is literal" '{"appId":"wm.Class","label":"wm.Class"}' "$(field '.items[4]')"
xdg_cfg pin wmxclass >/dev/null
check "pin matches StartupWMClass" '{"desktop":"org.example.WmApp"}' "$(field '.items[5]')"

sandbox "$BASE"
cfg unpin 0 >/dev/null
check "unpin drops the slot" 2 "$(field '.items | length')"
check "unpin renumbers the rest" '{"spacer":true}' "$(field '.items[0]')"

sandbox "$BASE"
cfg move 0 2 >/dev/null
check "move reorders" '{"showApps":true}' "$(field '.items[1]')"
cfg move 1 99 >/dev/null
check "move clamps to the end" '{"desktop":"kitty"}' "$(field '.items[1]')"

sandbox "$BASE"
check "unpin rejects a bad index" 1 "$(cfg_rc unpin 99)"
check "move rejects a bad source" 1 "$(cfg_rc move 9 0)"
check "unpin rejects a negative index" 1 "$(cfg_rc unpin -- -1)"
check "a rejected edit changes nothing" "$BASE_CANON" "$(whole)"

# ------------------------------------------------------- rename / set-icon
echo
echo "rename / set-icon"
sandbox "$BASE"
cfg rename 0 '  My Terminal ' >/dev/null
check "rename sets a trimmed label" '{"desktop":"kitty","label":"My Terminal"}' "$(field '.items[0]')"
cfg rename 0 '' >/dev/null
check "an empty rename clears the label" '{"desktop":"kitty"}' "$(field '.items[0]')"
cfg rename 0 '$(touch pwned)' >/dev/null
check "rename stores shell text literally" '$(touch pwned)' "$(field '.items[0].label')"
check "rename rejects a bad index" 1 "$(cfg_rc rename 9 x)"

sandbox "$BASE"
cfg set-icon 0 utilities-terminal >/dev/null
check "set-icon takes an icon name" '{"desktop":"kitty","icon":"utilities-terminal"}' "$(field '.items[0]')"
cfg set-icon 0 $'\uf120' >/dev/null
check "set-icon takes a glyph (and drops the icon)" 'true' "$(field '.items[0] == {"desktop":"kitty","glyph":"\uf120"}')"
cfg set-icon 0 default >/dev/null
check "set-icon default drops both" '{"desktop":"kitty"}' "$(field '.items[0]')"
touch "$SANDBOX/icon.png"
# shellcheck disable=SC2088 # the literal ~ is what's under test
HOME="$SANDBOX" "$CONFIG" set-icon 0 '~/icon.png' >/dev/null 2>&1
check "set-icon expands ~ in a path" "$SANDBOX/icon.png" "$(field '.items[0].icon')"
check "set-icon rejects a missing file" 1 "$(cfg_rc set-icon 0 /no/such/icon.png)"
check "set-icon rejects shell text" 1 "$(cfg_rc set-icon 0 'a b; c')"

# ----------------------------------------------------------------- preset
echo
echo "preset"
sandbox '{"plugins":[{"id":"animated.dock","autohide":false,"glow":true,"items":[{"desktop":"kitty"}]}]}'
cfg preset floating >/dev/null
check "preset sets the look" '"pill" 0.75 "dots" true false' "$(field '[.cornerShape, .backgroundOpacity, .runningIndicator, .shadow, .glow] | map(tojson) | join(" ")')"
check "preset keeps behaviour and items" 'false [{"desktop":"kitty"}]' "$(field '"\(.autohide) \(.items | tojson)"')"
check "preset rejects an unknown name" 1 "$(cfg_rc preset shiny)"
cfg preset glass >/dev/null
check "glass starts dark" '"clear" "dark" 0.2' "$(field '[.glass, .glassTone, .backgroundOpacity] | map(tojson) | join(" ")')"
cfg preset frosted light >/dev/null
check "frosted takes a tone" '"frosted" "light" 0.5' "$(field '[.glass, .glassTone, .backgroundOpacity] | map(tojson) | join(" ")')"
cfg preset liquid >/dev/null
check "liquid keeps the tone in use" '"liquid" "light" 0.12 22' "$(field '[.glass, .glassTone, .backgroundOpacity, .cornerRadius] | map(tojson) | join(" ")')"
check "preset rejects an unknown tone" 1 "$(cfg_rc preset glass pink)"
cfg preset classic >/dev/null
check "a plain preset leaves glass" 'null null null' "$(field '[.glass, .glassTone, .cornerRadius] | map(tojson) | join(" ")')"

# ------------------------------------------------------------ saved styles
echo
echo "saved styles"
sandbox '{"plugins":[{"id":"animated.dock","iconSize":60,"cornerShape":"pill","edge":"left","autohide":false,"items":[{"desktop":"kitty"}]}]}'
cfg style-save "My Pill" >/dev/null
check "style-save snapshots only the look" '{"iconSize":60,"cornerShape":"pill"}' "$(field '.savedStyles["My Pill"]')"
cfg set iconSize 30 >/dev/null
cfg set shadow true >/dev/null
cfg style-save Small >/dev/null
cfg style-apply "My Pill" >/dev/null
check "style-apply restores the look exactly" '60 "pill" null' "$(field '[.iconSize, .cornerShape, .shadow] | map(tojson) | join(" ")')"
check "style-apply leaves position, behaviour and items" '"left" false 1' "$(field '[.edge, .autohide, (.items | length)] | map(tojson) | join(" ")')"
check "style-list prints the names" 'My Pill,Small' "$(cfg style-list | paste -sd,)"
check "style-save rejects shell text" 1 "$(cfg_rc style-save 'a;b')"
check "style-apply rejects an unknown name" 1 "$(cfg_rc style-apply Nope)"
cfg reset >/dev/null
check "reset keeps saved styles" 2 "$(field '.savedStyles | length')"
cfg style-delete Small >/dev/null
cfg style-delete "My Pill" >/dev/null
check "deleting the last style drops savedStyles" null "$(field '.savedStyles')"
check "set can't write savedStyles" 1 "$(cfg_rc set savedStyles '{}')"

# The dock reads the same style keys the configurator saves.
style_lists_match() {
  local a b
  a=$(sed -n '/^STYLE_KEYS=(/,/^)/p' "$CONFIG" | tr -d '\n' | sed 's/.*(\(.*\))/\1/' | tr -s ' ' '\n' | sed '/^$/d' | sort)
  b=$(sed -n '/property var styleKeys/,/\]/p' "$REPO/Dock.qml" | grep -oE '"[a-zA-Z]+"' | tr -d '"' | sort)
  [[ -n $a && $a == "$b" ]] && echo yes
}
check "Dock.qml and the configurator agree on style keys" yes "$(style_lists_match)"

# ------------------------------------------------------------------ reset
echo
echo "reset"
sandbox '{"plugins":[{"id":"animated.dock","iconSize":60,"edge":"left","isolate":"workspace","monitors":["DP-1"],"barSyncConsent":true,"items":[{"desktop":"kitty"}]}]}'
cfg reset >/dev/null
check "reset drops settings, keeps items and consent" '{"id":"animated.dock","barSyncConsent":true,"items":[{"desktop":"kitty"}]}' "$(entry)"

# -------------------------------------------------------------------- set
echo
echo "set"
sandbox "$BASE"
cfg set iconSize 60 >/dev/null
check "set writes a number" 60 "$(field '.iconSize')"
check "set leaves items alone" '{"desktop":"kitty"}' "$(field '.items[0]')"
check "set accepts booleans" "true" "$(
  cfg set monochrome true >/dev/null
  field '.monochrome'
)"
cfg set iconSize null >/dev/null
check "set null removes the key" "null" "$(field '.iconSize')"
cfg set reserveSpace false >/dev/null
check "set writes reserveSpace" "false" "$(field '.reserveSpace')"
check "a refused key is not written" "null" "$(field '.icnoSize')"

sandbox "$BASE"
check "an unknown key is refused" 1 "$(cfg_rc set icnoSize 99)"
check "set refuses id" 1 "$(cfg_rc set id '"x"')"
check "set refuses items" 1 "$(cfg_rc set items '[]')"
check "set rejects non-JSON" 1 "$(cfg_rc set iconSize 44abc)"
check "nothing was written" "$BASE_CANON" "$(whole)"

# -------------------------------------------------------------- integrity
echo
echo "config integrity"
sandbox "$BASE"
cfg set iconSize 60 >/dev/null
check "the file stays valid JSON" "yes" "$(jq -e . "$(cfgfile)" >/dev/null 2>&1 && echo yes)"
check "the bar section survives" "omarchy.bar" "$(jq -r '.bar.id' "$(cfgfile)")"
check "other plugins survive" "1" "$(jq -r '[.plugins[] | select(.id != "animated.dock")] | length' "$(cfgfile)")"
check "permissions survive" "644" "$(stat -c '%a' "$(cfgfile)")"
check "a backup is written" "yes" "$([[ -f $(cfgfile).bak ]] && echo yes)"

# Six writes in a row must not leave the directory littered forever.
sandbox "$BASE"
for i in 1 2 3 4 5 6 7 8; do cfg set iconSize "$i" >/dev/null; done
check "backups are pruned to the newest 5" "5" "$(find "$(dirname "$(cfgfile)")" -maxdepth 1 -name 'shell.json.bak.2*' | wc -l)"

# A file with no dock entry must not gain one, and must say why.
sandbox '{"plugins":[{"id":"other.plugin"}]}'
out=$(cfg set iconSize 60)
check "a missing entry is refused" 1 "$(cfg_rc set iconSize 60)"
check "the refusal explains itself" "yes" \
  "$(grep -q 'no animated.dock entry' <<<"$out" && echo yes)"

# seed-defaults must add what is missing without touching what is there.
sandbox '{"plugins":[{"id":"animated.dock","edge":"top","iconSize":60}]}'
cfg seed-defaults >/dev/null
check "seed keeps a hand-tuned key" "top" "$(field '.edge')"
check "seed keeps a hand-tuned number" 60 "$(field '.iconSize')"
check "seed adds the style defaults" 0.35 "$(field '.backgroundOpacity')"
check "seed adds the starter items" 5 "$(field '.items | length')"
cfg seed-defaults >/dev/null
check "seed is idempotent" 5 "$(field '.items | length')"

sandbox '{"plugins":[{"id":"animated.dock"}]}'
cfg seed-defaults >/dev/null
check "a bare entry gets the full defaults" 44 "$(field '.iconSize')"

sandbox "$BASE"
check "an entry with items is left alone" "yes" \
  "$(grep -q 'already has items' <<<"$(cfg seed-defaults)" && echo yes)"
check "…and its items are untouched" 3 "$(field '.items | length')"

# ---------------------------------------------------- dock-level subcommands
# The mirroring subcommands (opacity, corner-shape, glow*) only touch the
# taskbar when the matching sync flag is on, and turning it on installs
# taskbar support — which needs a real plugins dir. With the flags off they
# are plain dock writes, and that is what is exercised here.
echo
echo "dock-level subcommands"
sandbox "$BASE"
cfg opacity 0.5 >/dev/null
check "opacity sets the dock's own value" 0.5 "$(field '.backgroundOpacity')"
check "opacity leaves the taskbar alone" "null" "$(jq -r '.bar.backgroundOpacity // "null"' "$(cfgfile)")"
check "opacity accepts a percentage" 40 "$(
  cfg opacity 40 >/dev/null
  field '.backgroundOpacity'
)"
check "opacity rejects nonsense" 1 "$(cfg_rc opacity abc)"

sandbox "$BASE"
cfg corner-shape pill >/dev/null
check "corner-shape writes the shape" "pill" "$(field '.cornerShape')"
check "corner-shape leaves the taskbar alone" "null" "$(jq -r '.bar.cornerShape // "null"' "$(cfgfile)")"
check "corner-shape rejects a bad shape" 1 "$(cfg_rc corner-shape lozenge)"

sandbox "$BASE"
cfg glow true >/dev/null
check "glow writes the flag" "true" "$(field '.glow')"
cfg glow-amount 0.25 >/dev/null
check "glow-amount writes the strength" 0.25 "$(field '.glowAmount')"
cfg glow-focus bottom >/dev/null
check "glow-focus writes the emphasis" "bottom" "$(field '.glowFocus')"
check "glow-focus rejects a bad focus" 1 "$(cfg_rc glow-focus sideways)"

# --------------------------------------------------------------- bar safety
# The on-load refresh is opt-in and ownership-checked: it must do nothing while
# sync is off, and it must never rewrite a bar the dock did not create.
echo
echo "bar safety"

# A user's own taskbar plugin: an omarchy.bar clone with no dock markers, or a
# wholly unrelated bar. The dock must never rewrite either.
fake_bar() {
  local id=$1 cloned=$2
  mkdir -p "$SANDBOX/.config/omarchy/plugins/$id"
  printf 'import Quickshell\n// user bar\n' >"$SANDBOX/.config/omarchy/plugins/$id/Bar.qml"
  if [[ $cloned == yes ]]; then
    printf '{"omarchy":{"clonedFrom":"omarchy.bar"}}' \
      >"$SANDBOX/.config/omarchy/plugins/$id/manifest.json"
  else
    printf '{"id":"%s"}' "$id" >"$SANDBOX/.config/omarchy/plugins/$id/manifest.json"
  fi
}
barfile() { echo "$SANDBOX/.config/omarchy/plugins/$1/Bar.qml"; }

# Sync off: refresh-bar is a no-op even with a non-stock bar active.
sandbox "$BASE"
fake_bar someone.bar no
jq '.bar.id = "someone.bar"' <<<"$BASE" >"$(cfgfile)"
before=$(cat "$(barfile someone.bar)")
check "refresh-bar is a no-op with sync off" 0 "$(cfg_rc refresh-bar)"
check "refresh-bar leaves an active bar alone with sync off" "$before" "$(cat "$(barfile someone.bar)")"

# Sync on, but the active bar is the user's own unrelated bar: still untouched.
sandbox "$BASE"
fake_bar someone.bar no
jq '.bar.id = "someone.bar"
  | .plugins |= map(if .id == "animated.dock" then .matchBarOpacity = true else . end)' \
  <<<"$BASE" >"$(cfgfile)"
before=$(cat "$(barfile someone.bar)")
check "refresh-bar ignores an unrelated active bar" 0 "$(cfg_rc refresh-bar)"
check "…and does not rewrite it" "$before" "$(cat "$(barfile someone.bar)")"

# Sync on, active bar is a user-made omarchy.bar clone (no dock markers): the
# dock does not own it, so it is left alone.
sandbox "$BASE"
fake_bar mine.bar yes
jq '.bar.id = "mine.bar"
  | .plugins |= map(if .id == "animated.dock" then .matchBarGlow = true else . end)' \
  <<<"$BASE" >"$(cfgfile)"
before=$(cat "$(barfile mine.bar)")
check "refresh-bar ignores a user-made omarchy.bar clone" 0 "$(cfg_rc refresh-bar)"
check "…and does not rewrite it" "$before" "$(cat "$(barfile mine.bar)")"

# ensure-bar refuses to patch a bar the dock does not own, and says why.
sandbox "$BASE"
fake_bar someone.bar no
jq '.bar.id = "someone.bar"' <<<"$BASE" >"$(cfgfile)"
before=$(cat "$(barfile someone.bar)")
out=$(cfg ensure-bar 2>&1)
check "ensure-bar refuses an unrelated active bar" 1 "$(cfg_rc ensure-bar)"
check "ensure-bar leaves the unrelated bar untouched" "$before" "$(cat "$(barfile someone.bar)")"
check "ensure-bar explains the refusal" "yes" \
  "$(grep -q 'not an animated.dock clone' <<<"$out" && echo yes)"

# --------------------------------------------------------------- bar consent
# Nothing may touch a bar until the user opts in. consent-bar records that
# one-time OK (barSyncConsent) and changes nothing else.
echo
echo "bar consent"

sandbox "$BASE"
check "consent-bar records the opt-in" 0 "$(cfg_rc consent-bar)"
check "…sets barSyncConsent" "true" "$(field '.barSyncConsent')"
check "…changes nothing but barSyncConsent" \
  "$(jq -cS '(.plugins[] | select(.id=="animated.dock")) |= del(.barSyncConsent)' <<<"$BASE_CANON")" \
  "$(whole | jq -cS '(.plugins[] | select(.id=="animated.dock")) |= del(.barSyncConsent)')"

# consent-bar is idempotent: a second run changes nothing.
sandbox "$BASE"
cfg consent-bar >/dev/null 2>&1
once=$(whole)
cfg consent-bar >/dev/null 2>&1
check "consent-bar is idempotent" "$once" "$(whole)"

# The gate: with no consent and a non-stock active bar, the internal installer
# refuses. bar-opacity reaches the installer directly (it is the slider push),
# so with consent cleared it must refuse and point at the opt-in.
sandbox "$BASE"
fake_bar someone.bar no
jq '.bar.id = "someone.bar"' <<<"$BASE" >"$(cfgfile)"
before=$(cat "$(barfile someone.bar)")
out=$(cfg bar-opacity 0.5 2>&1)
check "no consent + unrelated bar is refused" 1 "$(cfg_rc bar-opacity 0.5)"
check "…and says to opt in first" "yes" \
  "$(grep -q 'needs your OK first' <<<"$out" && echo yes)"
check "…and leaves the bar untouched" "$before" "$(cat "$(barfile someone.bar)")"

# HANCORE-linux: stock bar active + a pre-existing user-owned clone + consent
# on must still be refused — the dock may not take over a clone it did not
# create just because the stock bar happens to be active. The code switches to
# plugins/<user>.bar (= $clone_id), so that is the clone that must be checked.
sandbox "$BASE"
clone_id="${USER:-$(id -un)}.bar"
fake_bar "$clone_id" yes
jq '.bar.id = "omarchy.bar"
  | .plugins |= map(if .id == "animated.dock" then .barSyncConsent = true else . end)' \
  <<<"$BASE" >"$(cfgfile)"
before=$(cat "$(barfile "$clone_id")")
check "stock bar + pre-existing user-owned clone is refused" 1 "$(cfg_rc ensure-bar)"
check "…and leaves the pre-existing clone untouched" "$before" "$(cat "$(barfile "$clone_id")")"
check "…and explains it is not dock-owned" "yes" \
  "$(grep -q 'not an animated.dock clone' <<<"$(cfg ensure-bar 2>&1)" && echo yes)"

# ------------------------------------------------- hover previews and icons
echo
echo "hover previews and theme icons"
sandbox "$BASE"
cfg set hoverPreviews false >/dev/null
check "hoverPreviews can be turned off" "false" "$(cfg state | jq -c .hoverPreviews)"
cfg set themedIcons true >/dev/null
cfg style-save Themed >/dev/null
check "a saved style keeps themedIcons but not hoverPreviews" '[true,null]' \
  "$(cfg state | jq -c '.savedStyles.Themed | [.themedIcons, .hoverPreviews]')"

# ------------------------------------------- taskbar follows the material
echo
echo "taskbar look"
LOOK='.bar | [.background, .dockLook, .dockTone, .dockBackground]'
SYNCED=$(jq '.bar.id = "me.bar" | .bar.background = "glassy"
  | .plugins |= map(if .id == "animated.dock" then .matchBarOpacity = true else . end)' <<<"$BASE")
sandbox "$SYNCED"
cfg set glass '"frosted"' >/dev/null
cfg set glassTone '"light"' >/dev/null
check "a synced taskbar mirrors glass and tone" '["opaque","frosted","light","glassy"]' "$(jq -c "$LOOK" "$(cfgfile)")"
cfg set glass null >/dev/null
check "…and the plain card" '["opaque","card","light","glassy"]' "$(jq -c "$LOOK" "$(cfgfile)")"
cfg matchbar-opacity false >/dev/null
check "…and gets its own background back when sync ends" '["glassy",null,null,null]' "$(jq -c "$LOOK" "$(cfgfile)")"
sandbox "$(jq '.plugins |= map(if .id == "animated.dock" then .matchBarOpacity = true else . end)' <<<"$BASE")"
before=$(jq -c .bar "$(cfgfile)")
cfg set iconSize 50 >/dev/null
check "the stock bar is left alone" "$before" "$(jq -c .bar "$(cfgfile)")"

# ------------------------------------------------------------- read-only
echo
echo "read-only commands"
sandbox "$BASE"
check "default-items prints an array" "yes" \
  "$(cfg default-items | jq -e 'type == "array" and length > 0' >/dev/null 2>&1 && echo yes)"
check "default-items starts with the Menu icon and a divider" '[true,true]' \
  "$(cfg default-items | jq -c '[.[0].showApps == true, .[1].spacer == true]')"
check "default-items writes nothing" "$BASE_CANON" "$(whole)"
rm -f "$(cfgfile)"
check "default-items needs no shell.json" 0 "$(cfg_rc default-items)"

sandbox "$BASE"
check "state prints the entry" "yes" "$(cfg state | jq -e '.iconSize == 44' >/dev/null 2>&1 && echo yes)"

# The help text is generated from the same list `set` validates against, so a
# key missing from one of them shows up here.
help_lists_keys() {
  local out missing=0 k
  out=$("$CONFIG" --help)
  for k in animation autohide backgroundOpacity border cornerShape edge edgeGap \
    fullWidth gaussianZoom glyphScale hoverPreviews iconSize labels magnify monochrome \
    reserveSpace runningIndicator showWhenEmpty spacing themedIcons tiles tooltips zoom zoomRaise; do
    grep -qw -- "$k" <<<"$out" || missing=1
  done
  [[ $missing == 0 ]] && echo yes
}
check "--help lists every settable key" "yes" "$(help_lists_keys)"

echo "folders"
sandbox "$BASE"
cfg set items '[]' >/dev/null
jq '(.plugins[] | select(.id=="animated.dock")).items = [{"showApps":true},{"desktop":"a"},{"desktop":"b"},{"spacer":true},{"desktop":"c"}]' "$(cfgfile)" >"$SANDBOX/t" && cp "$SANDBOX/t" "$(cfgfile)"
check "group: an app onto an app makes a folder" 0 "$(cfg_rc group 2 1)"
check "group: both apps are inside, target first" '["a","b"]' "$(field '.items[1].items | map(.desktop)')"
cfg group 3 1 >/dev/null
check "group: an app onto a folder joins it" '["a","b","c"]' "$(field '.items[1].items | map(.desktop)')"
before=$(whole)
check "group: a divider is refused" 1 "$(cfg_rc group 2 1)"
check "group: the menu icon is refused" 1 "$(cfg_rc group 1 0)"
check "group: a refusal changes nothing" "$before" "$(whole)"
cfg pin b >/dev/null
check "pin: an app inside a folder is already pinned" "$before" "$(whole)"
cfg folder-take 1 0 >/dev/null
check "folder-take: the app lands after the folder" '["b","c"]/a' "$(field '(.items[1].items | map(.desktop) | tojson) + "/" + .items[2].desktop')"
cfg folder-take 1 0 >/dev/null
check "folder-take: a folder of one becomes the app" '["c","b","a"]' "$(field '[.items[1:4][].desktop]')"
cfg group 1 2 >/dev/null
cfg ungroup 1 >/dev/null
check "ungroup: the apps go back on the dock" '["b","c","a"]' "$(field '[.items[1:4][].desktop]')"

echo "undo"
sandbox "$BASE"
snap=$(entry)
before=$(whole)
cfg preset liquid >/dev/null
cfg restore "$snap" >/dev/null
check "restore: undoes a preset exactly" "$before" "$(whole)"
cfg reset >/dev/null
cfg restore "$snap" >/dev/null
check "restore: undoes a reset exactly" "$before" "$(whole)"
check "restore: refuses what is not an object" 1 "$(cfg_rc restore '[1]')"

echo "preset pictures"
# The picker draws each preset from a table in Dock.qml; every key it lists
# must be what the configurator really writes.
for name in minimal classic floating glass frosted liquid; do
  sandbox "$BASE"
  cfg preset "$name" >/dev/null
  drawn=$(sed -n "s/.*key: \"$name\", label: [^,]*, look: \({.*}\) },\{0,1\}\$/\1/p" "$REPO/Dock.qml" |
    sed 's/\([{,] *\)\([A-Za-z]*\):/\1"\2":/g')
  check "preset $name is drawn as it is applied" "true" \
    "$(jq -n --argjson d "${drawn:-null}" --argjson e "$(entry)" '($d | type) == "object" and all($d | to_entries[]; $e[.key] == .value)')"
done

echo "first install"
sandbox "$BASE"
jq '(.plugins[] | select(.id == "animated.dock")) = {id: "animated.dock"}' "$(cfgfile)" >"$SANDBOX/t" && cp "$SANDBOX/t" "$(cfgfile)"
cfg seed-defaults >/dev/null
fresh=$(entry)
cfg preset minimal >/dev/null
check "first install starts on the Minimal preset" "$(jq -cS . <<<"$fresh")" "$(entry | jq -cS .)"
check "first install asks for the welcome" "false" "$(jq .welcomed <<<"$fresh")"

echo "share codes"
sandbox "$BASE"
cfg preset frosted light >/dev/null
look=$(field 'del(.items, .savedStyles)')
code=$(cfg style-export)
cfg preset classic >/dev/null
cfg style-import "$code" >/dev/null
check "share: a code brings the look back" "$look" "$(field 'del(.items, .savedStyles)')"
cfg style-import "$code" >/dev/null
check "share: importing twice keeps both" '["Shared look","Shared look 2"]' "$(field '.savedStyles | keys')"
before=$(whole)
check "share: nonsense is refused" 1 "$(cfg_rc style-import 'ADOCK1.abcd')"
check "share: nonsense changes nothing" "$before" "$(whole)"
bad=$(printf '%s' '{"n":"$(id)","s":{"iconSize":9999,"items":[],"edge":"top","glass":"a b;c","zoom":0.3,"spacing":{"x":1}}}' | gzip -9n | base64 -w0 | tr '+/' '-_' | tr -d '=')
cfg style-import "ADOCK1.$bad" >/dev/null
check "share: only known keys with sane values survive" '{"zoom":0.3}' "$(field '.savedStyles["Shared look 3"]')"

echo "profiles"
sandbox "$BASE"
cfg matchbar-opacity false >/dev/null
main=$(field 'del(.profiles, .profile)')
cfg profile-save Work >/dev/null
check "profile: starts as a copy and is switched to" 'true/Work' "$(field '((.profiles.Work.items == .items) | tostring) + "/" + .profile')"
cfg --profile Work unpin 0 >/dev/null
cfg --profile Work set iconSize 60 >/dev/null
cfg --profile Work preset liquid >/dev/null
check "profile: edits stay in the profile" "$main" "$(field 'del(.profiles, .profile)')"
check "profile: and land there" '60/liquid' "$(field '(.profiles.Work.look.iconSize | tostring) + "/" + .profiles.Work.look.glass')"
check "profile: one item fewer than the main dock" "1" "$(field '(.items | length) - (.profiles.Work.items | length)')"
cfg --profile Work set autohide false >/dev/null
check "profile: behaviour is shared" "false/null" "$(field '(.autohide | tostring) + "/" + (.profiles.Work.look.autohide | tostring)')"
cfg profile-rule Work monitors '["DP-1"]' >/dev/null
check "profile: rule recorded" '["DP-1"]' "$(field '.profiles.Work.monitors')"
check "profile: unknown profile is refused" 1 "$(cfg_rc --profile Nope unpin 0)"
cfg profile-delete Work >/dev/null
check "profile: deleting tidies up" 'null/null' "$(field '(.profiles | tostring) + "/" + (.profile | tostring)')"

echo "shortcut"
sandbox "$BASE"
cfg set shortcut '{"keys":"SUPER + ALT + code:61","code":61,"label":"/"}' >/dev/null
check "shortcut: a combination is stored" 'SUPER + ALT + code:61' "$(field '.shortcut.keys')"
check "shortcut: anything but plain keys is refused" 1 "$(cfg_rc set shortcut '{"keys":"A\") os.exit() --"}')"
check "shortcut: a line break is refused" 1 "$(cfg_rc set shortcut '{"keys":"SUPER + A\n"}')"
check "shortcut: a bare string is refused" 1 "$(cfg_rc set shortcut '"SUPER + A"')"
check "shortcut: a refusal changes nothing" 'SUPER + ALT + code:61' "$(field '.shortcut.keys')"
cfg reset >/dev/null
check "shortcut: reset keeps it" 'SUPER + ALT + code:61' "$(field '.shortcut.keys')"
cfg set shortcut null >/dev/null
check "shortcut: null removes it" null "$(field '.shortcut')"

# -------------------------------------------------------------------- done
echo
if ((FAIL > 0)); then
  printf '\033[31m%d passed, %d failed\033[0m\n' "$PASS" "$FAIL"
  exit 1
fi
printf '\033[32m%d passed\033[0m\n' "$PASS"
