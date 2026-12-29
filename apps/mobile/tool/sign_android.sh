#!/usr/bin/env bash
# Signs an APK built by the "Android test build" workflow with FamilyLine's real
# key. The key stays outside this public repository. Every build has to use the
# same key, or phones refuse to update the app.
#
#   KEYSTORE=familyline-upload.p12 KEYSTORE_PASSWORD=... APKSIGNER=apksigner.jar \
#     tool/sign_android.sh app-release.apk FamilyLine.apk
set -euo pipefail
: "${KEYSTORE:?}" "${KEYSTORE_PASSWORD:?}" "${APKSIGNER:?}"
export KEYSTORE_PASSWORD
java -jar "$APKSIGNER" sign --ks "$KEYSTORE" --ks-type PKCS12 --ks-key-alias upload \
  --ks-pass env:KEYSTORE_PASSWORD --out "$2" "$1"
java -jar "$APKSIGNER" verify --print-certs "$2"
