#!/bin/sh
# Creates a self-signed code-signing certificate "Layout Local Signing" in the login
# keychain. Signing with a stable identity (instead of ad-hoc "-") means macOS keeps
# the Accessibility permission when you rebuild the app.
set -eu

NAME="Layout Local Signing"
if security find-identity -p codesigning | grep -q "\"$NAME\""; then
    echo "Certyfikat \"$NAME\" już istnieje."
    exit 0
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cert.cnf" >/dev/null 2>&1
openssl pkcs12 -export -legacy -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -out "$TMP/cert.p12" -passout pass:layout >/dev/null 2>&1 \
  || openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -out "$TMP/cert.p12" -passout pass:layout >/dev/null 2>&1

security import "$TMP/cert.p12" -k "$HOME/Library/Keychains/login.keychain-db" \
    -P layout -T /usr/bin/codesign
echo "Ustawiam zaufanie do podpisywania kodu (system poprosi o hasło)…"
security add-trusted-cert -d -r trustRoot -p codeSign \
    -k "$HOME/Library/Keychains/login.keychain-db" "$TMP/cert.pem"

security find-identity -p codesigning | grep "$NAME"
echo "Gotowe. Teraz: make reset-permissions && make install"
