#!/bin/zsh
# take_27p.sh <name> <TestName>   one take of the proactive App Preview (make_27_proactive.py): Redde
# reinstalled fresh on this video's own simulator, the status bar at 9:41, the UI test recorded.
# SIM defaults to "Redde proactive video 11-23"; the iPad's take passes its own.
set -u
export SIM=${SIM:-A93FC282-6C73-498B-B69B-D84CDDD8580D} DD=${DD:-DerivedData-video27}
V=${0:A:h}
xcrun simctl uninstall $SIM com.goosehouse.echo 2>/dev/null
# As UTC, then the time again on its own: otherwise the iPad's status bar names the wrong weekday (iOS 27.0, day_status.sh).
xcrun simctl status_bar $SIM override --time "2026-11-23T14:41:00.000Z" --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
xcrun simctl status_bar $SIM override --time "2026-11-23T14:41:00.000Z"
$V/record.sh --test $1 $2
