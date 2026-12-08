#!/bin/zsh
# take_28p.sh <name> <TestName> [HH:MM]   one take of the 2.7–2.8 Reddit video (make_28_proactive.py):
# Redde reinstalled fresh on this video's own simulator, the Code theme (dark), the status bar at
# 9:41 (or the scene's own time, for a notification that names one), the UI test recorded.
# SIM defaults to "Redde video 12-08" (iPhone 17 Pro Max, iOS 27.2).
set -u
export SIM=${SIM:-6B1E7D89-225E-4A76-8603-B350C1DDD3FF} DD=${DD:-DerivedData-video28}
export TEST_RUNNER_PROMO_THEME=${TEST_RUNNER_PROMO_THEME:-claudeCode} TEST_RUNNER_PROMO_APPEARANCE=${TEST_RUNNER_PROMO_APPEARANCE:-dark}
V=${0:A:h}
clock=${3:-09:41}
t=$(/bin/date -j -u -v+5H -f "%Y-%m-%d %H:%M" "2026-12-08 $clock" "+%Y-%m-%dT%H:%M:00.000Z")   # (Eastern, December)
# As UTC, then the time again on its own (day_status.sh): the wrong weekday otherwise.
xcrun simctl uninstall $SIM com.goosehouse.echo 2>/dev/null
xcrun simctl status_bar $SIM override --time "$t" --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
xcrun simctl status_bar $SIM override --time "$t"
$V/record.sh --test $1 $2
