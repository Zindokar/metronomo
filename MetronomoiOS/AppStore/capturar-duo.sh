#!/bin/zsh
# Saca las capturas de la App Store del iPhone Duo desde su simulador, con la barra de estado
# limpia y en los tres idiomas. La app tiene que estar instalada (compilación Debug: el argumento
# «-capturaSonando» solo existe en Debug).
#
# uso: capturar-duo.sh UDID PANTALLA CARPETA
#   PANTALLA 1 = Duo cerrado (1398 × 2034), 3 = Duo abierto (2007 × 2853).
#   Para la pantalla abierta en vertical, abre el Duo y gíralo antes de ejecutar el script.
#   Los números de pantalla salen de «xcrun simctl io UDID screenshot» sin --display.
set -e
UDID=$1; PANTALLA=$2; CARPETA=$3
BID=com.zindokar.novametronome
TMP=$(mktemp -d)
mkdir -p "$CARPETA"
xcrun simctl status_bar $UDID override --time 9:41 --batteryState charged --batteryLevel 100

captura() { # idioma nombre bpm tiempos subdivisión [tiempo,sub]
  local L=$1 NOMBRE=$2 PLAY=$6 LOC
  xcrun simctl terminate $UDID $BID 2>/dev/null || true
  local PREF="$(xcrun simctl get_app_container $UDID $BID data)/Library/Preferences/$BID"
  xcrun simctl spawn $UDID defaults write "$PREF" bpm -int $3
  xcrun simctl spawn $UDID defaults write "$PREF" beats -int $4
  xcrun simctl spawn $UDID defaults write "$PREF" subIndex -int $5
  xcrun simctl spawn $UDID defaults write "$PREF" vol -int 80
  xcrun simctl spawn $UDID defaults write "$PREF" subVol -int 85
  xcrun simctl spawn $UDID defaults write "$PREF" accent -bool true
  case $L in es) LOC=es_ES;; en) LOC=en_US;; pt) LOC=pt_BR;; esac
  local ARGS=(-AppleLanguages "($L)" -AppleLocale $LOC)
  [[ -n $PLAY ]] && ARGS+=(-capturaSonando $PLAY)
  xcrun simctl launch $UDID $BID $ARGS >/dev/null
  sleep 2.5
  xcrun simctl io $UDID screenshot --display=$PANTALLA --type=png "$TMP/c.png" >/dev/null 2>&1
  # La App Store no admite transparencia: se pasa por JPEG para quitar el canal alfa.
  sips -s format jpeg -s formatOptions best "$TMP/c.png" --out "$TMP/c.jpg" >/dev/null
  sips -s format png "$TMP/c.jpg" --out "$CARPETA/$L-$NOMBRE.png" >/dev/null
  echo "$CARPETA/$L-$NOMBRE.png"
}

for L in es en pt; do
  captura $L 1-sonando 96 4 2 0,1
  captura $L 2-siete-tiempos 172 7 1 3,0
  captura $L 3-parado 120 4 0
done
xcrun simctl status_bar $UDID clear
rm -rf "$TMP"
