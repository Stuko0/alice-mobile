#!/usr/bin/env bash
# Create the release keystore OUTSIDE the repository and wire it locally.
#
#   scripts/create_keystore.sh
#
# Writes (mode 0600):
#   ~/.alice/mobile-signing/alice-mobile.jks
#   ~/.alice/mobile-signing/credentials.txt
# and android/key.properties (gitignored).
#
# Upload the same material to CI (the values are read from credentials.txt):
#   gh secret set ANDROID_KEYSTORE_BASE64 < <(base64 -w0 "$KEYSTORE")
#   gh secret set ANDROID_KEY_ALIAS      < <(grep ^keyAlias= ... )
#   gh secret set ANDROID_KEY_PASSWORD   < <(grep ^keyPassword= ... )
#   gh secret set ANDROID_STORE_PASSWORD < <(grep ^storePassword= ... )
set -euo pipefail
cd "$(dirname "$0")/.."

SIGN_DIR="${ALICE_MOBILE_SIGNING_DIR:-$HOME/.alice/mobile-signing}"
KEYSTORE="$SIGN_DIR/alice-mobile.jks"
CREDS="$SIGN_DIR/credentials.txt"
ALIAS="alice-mobile"

mkdir -p "$SIGN_DIR"
chmod 700 "$SIGN_DIR"

if [ -f "$KEYSTORE" ]; then
  echo "Keystore already exists: $KEYSTORE (leaving it untouched)"
else
  PASS=$(openssl rand -base64 24 | tr -d '/+=' | head -c 32)
  keytool -genkeypair -v \
    -keystore "$KEYSTORE" \
    -alias "$ALIAS" -keyalg RSA -keysize 4096 -validity 10000 \
    -storetype PKCS12 -storepass "$PASS" -keypass "$PASS" \
    -dname "CN=Alice Mobile, OU=Mobile, O=Stuko0, C=US" >/dev/null
  umask 077
  printf 'storePassword=%s\nkeyPassword=%s\nkeyAlias=%s\nstoreFile=%s\n' \
    "$PASS" "$PASS" "$ALIAS" "$KEYSTORE" > "$CREDS"
  chmod 600 "$KEYSTORE" "$CREDS"
  echo "Created $KEYSTORE and $CREDS"
fi

STORE_PASS=$(sed -n 's/^storePassword=//p' "$CREDS")
KEY_PASS=$(sed -n 's/^keyPassword=//p' "$CREDS")

cat > android/key.properties <<PROPS
storePassword=$STORE_PASS
keyPassword=$KEY_PASS
keyAlias=$ALIAS
storeFile=$KEYSTORE
PROPS
chmod 600 android/key.properties

echo "Wrote android/key.properties (gitignored)."
echo "Build: scripts/build_apk.sh fdroid"
echo
echo "To let CI sign with the same key (run from the repo root):"
echo "  base64 -w0 \"$KEYSTORE\" | gh secret set ANDROID_KEYSTORE_BASE64"
echo "  printf %s \"$ALIAS\"       | gh secret set ANDROID_KEY_ALIAS"
echo "  printf %s \"$KEY_PASS\"    | gh secret set ANDROID_KEY_PASSWORD"
echo "  printf %s \"$STORE_PASS\"  | gh secret set ANDROID_STORE_PASSWORD"
