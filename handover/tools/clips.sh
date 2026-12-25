# Clips of 1.99.0 for the before-and-now page. Usage (from run24/duo): bash clips.sh SHOTS_DIR OUT
S="$1"; O="$2"; P="../haptics/lab/Scripts/python.exe"
one() { "$P" -I ../better/py/clips2.py "$@"; }
one "$O/clip-open" -1 "$S/clip_appOpening1,${OPEN:-19,34},83,0" "$S/clip_appMoon1,${MOON:-10,32},83,1300"
one "$O/clip-save" -1 "$S/clip_appStar1,${SAVE:-8,62},83,500" "$S/clip_appStar1,${SAVED:-77,84},83,1400"
one "$O/clip-moon" 8 "$S/clip_appTap1,${TAP:-9,48},83,900"
one "$O/clip-path" -1 "$S/clip_appPath1,${WAY:-9,36},83,1800"
one "$O/clip-dipper" -1 "$S/clip_appMilestone1,${SEVEN:-12,72},83,1500"
