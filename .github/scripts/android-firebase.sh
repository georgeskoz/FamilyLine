#!/usr/bin/env bash
# Without the real google-services.json the app builds and opens, but nobody
# can sign in. Its values are public, like those of the iPhone app, so once
# Android is registered in Firebase the real file belongs in the repository.
set -euo pipefail
file=android/app/google-services.json
if [ -f "$file" ]; then
  echo 'Using the committed google-services.json.'
  exit 0
fi
echo '::warning::google-services.json is missing, so this build cannot sign in.'
cat > "$file" <<'JSON'
{
  "project_info": {
    "project_number": "6541454931",
    "project_id": "familyline-51af8",
    "storage_bucket": "familyline-51af8.firebasestorage.app"
  },
  "client": [
    {
      "client_info": {
        "mobilesdk_app_id": "1:6541454931:android:0000000000000000000000",
        "android_client_info": { "package_name": "com.ezetech.familyline" }
      },
      "oauth_client": [],
      "api_key": [{ "current_key": "AIzaSyPLACEHOLDER0000000000000000000000" }],
      "services": { "appinvite_service": { "other_platform_oauth_client": [] } }
    }
  ],
  "configuration_version": "1"
}
JSON
