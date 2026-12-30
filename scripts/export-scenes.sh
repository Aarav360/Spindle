#!/bin/zsh
# Exports every scene the app uses into App/Scenes, from art/scene/build_scene.py.
# Most of the work is the 228 tonearm frames per scene, which three Blender runs share: about
# three minutes a scene on an M5 Pro. The Night Train's curtains take about five more.
# Usage: scripts/export-scenes.sh [scene ...]   (only the arm: add --arm-only to the Blender run)
#
#   listening-room   the room, evening (the default)
#   late-night       the same room lit only by the lamp and candles
#   close-up         closer in on the turntable and the song card
#   night-train      a sleeper compartment at night
#   greenhouse       a potting bench under glass at dusk, and its light in layers for the moving
#                    day (another set of tonearm frames and five more pictures; needs Xcode)
#   turntable-only   just the turntable, transparent, for "on my wallpaper"
#                    (shares the listening room's camera and tonearm frames)
#
# Each export starts from scratch; logs go to $TMPDIR/turntable-export. Every scene is then
# packed (scripts/pack-scene.py): the same pixels in smaller files, with one shared set of the
# stand-in covers in App/Scenes/shared.
set -euo pipefail
cd "${0:A:h}/.."
B=/Applications/Blender.app/Contents/MacOS/Blender
LOGS="${TMPDIR:-/tmp}/turntable-export"
mkdir -p "$LOGS"
scenes=("$@")
(( ${#scenes} )) || scenes=(listening-room late-night close-up night-train greenhouse turntable-only)

PARTS=3   # Blender runs sharing the tonearm (or curtain) frames of a scene
arm() { parts arm "$@"; }
curtains() { parts curtain "$@"; }
parts() {  # arm|curtain, scene, blender args...: renders the frames, which run() then keeps
  local what=$1 name=$2 i pids=(); shift 2
  echo "== $name $what frames, $PARTS at a time ($(date +%T))"
  for (( i = 0; i < PARTS; i++ )); do
    "$B" -b --factory-startup --python art/scene/build_scene.py -- \
        --out /dev/null --res 3024x1964 --resume --export "App/Scenes/$name" --$what-part $i/$PARTS "$@" \
        > "$LOGS/$name-$what-$i.log" 2>&1 &
    pids+=($!)
  done
  for i in $pids; do wait $i || { echo "$what frames failed: see $LOGS/$name-$what-*.log"; return 1; }; done
}

run() {  # scene, blender args...
  local name=$1; shift
  echo "== $name ($(date +%T))"
  "$B" -b --factory-startup --python art/scene/build_scene.py -- \
      --out /dev/null --res 3024x1964 --samples 192 --resume --export "App/Scenes/$name" "$@" \
      > "$LOGS/$name.log" 2>&1 || { echo "failed: see $LOGS/$name.log"; tail -5 "$LOGS/$name.log"; return 1; }
  grep Exported "$LOGS/$name.log"
}

heic() {  # the room plates are opaque: HEIC is a tenth the size of PNG
  sips -s format heic -s formatOptions 90 "App/Scenes/$1/plate.png" --out "App/Scenes/$1/plate.heic" >/dev/null
  rm "App/Scenes/$1/plate.png"
}

curtains_heic() {  # HEIC keeps the see-through parts and is far smaller
  print -N App/Scenes/$1/curtains/*.png | xargs -0 -n 1 -P 6 zsh -c \
      'sips -s format heic -s formatOptions 80 "$1" --out "${1%.png}.heic" >/dev/null && rm "$1"' _
}

for s in $scenes; do
  rm -rf "App/Scenes/$s"
  case $s in
    listening-room) arm $s --framing wide --mood evening && run $s --framing wide --mood evening && heic $s ;;
    late-night)     arm $s --framing wide --mood late && run $s --framing wide --mood late && heic $s ;;
    close-up)       arm $s --framing close --mood evening && run $s --framing close --mood evening && heic $s ;;
    night-train)    arm $s --place train --framing wide && curtains $s --place train --framing wide \
                      && run $s --place train --framing wide && heic $s && curtains_heic $s ;;
    greenhouse)     arm $s --place greenhouse --framing wide && run $s --place greenhouse --framing wide && heic $s \
                      && arm $s --place greenhouse --framing wide --arm-day \
                      && run $s --place greenhouse --framing wide --day-only ;;
    turntable-only)
      [[ -d App/Scenes/listening-room/arm ]] || { echo "export listening-room first"; exit 1; }
      mkdir -p "App/Scenes/$s" && cp -R App/Scenes/listening-room/arm "App/Scenes/$s/arm"   # so --resume skips them
      run $s --framing wide --mood evening --turntable-only || exit 1
      # The frames are the Listening Room's: point at those instead of keeping a copy.
      rm -rf "App/Scenes/$s/arm"
      sed -i '' 's#"arm/#"../listening-room/arm/#' "App/Scenes/$s/scene.json" ;;
    *) echo "unknown scene: $s"; exit 1 ;;
  esac
  python3 scripts/pack-scene.py "App/Scenes/$s"
  if [[ $s == greenhouse ]]; then   # small pictures of its day for Settings, drawn by the app from what was just packed
    swift run -c release Spindle --day-pictures "$PWD/App/Scenes/$s/day/hours.png"
    sips -s format heic -s formatOptions 85 "App/Scenes/$s/day/hours.png" --out "App/Scenes/$s/day/hours.heic" >/dev/null
    rm "App/Scenes/$s/day/hours.png"
  fi
done
du -sh App/Scenes/*
