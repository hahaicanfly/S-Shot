#!/bin/bash
# Creates a local self-signed code-signing identity for S-Shot in the login keychain.
# With a fixed identity the app's designated requirement no longer changes on every build,
# so the Screen Recording permission survives rebuilds (ad-hoc signing pins it to the cdhash).
# Local development only: not issued by Apple, cannot be used to distribute the app. Any local
# process that runs /usr/bin/codesign as this user can sign with the key, so never use it for
# anything you ship.
# Usage: scripts/create-signing-cert.sh        (safe to re-run; does nothing if it exists)
# Undo:  security delete-identity -Z <SHA1>   (SHA1 from: security find-identity -p codesigning)
set -euo pipefail
umask 077

NAME="S-Shot Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "\"$NAME\" already exists in the login keychain; nothing to do."
    exit 0
fi

# Key material lives only in a private temp dir outside the repo and is removed on any exit.
WORK="$(mktemp -d)"
chmod 700 "$WORK"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/req.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
CNF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$WORK/req.cnf" \
    -keyout "$WORK/key8.pem" -out "$WORK/cert.pem" 2>/dev/null
# `security import -f openssl` wants a PKCS#1 ("BEGIN RSA PRIVATE KEY") key, not PKCS#8.
openssl rsa -in "$WORK/key8.pem" -out "$WORK/key.pem" 2>/dev/null

# Import key and certificate separately (no export password needed); the keychain pairs them
# into an identity. -T lets codesign use the private key without a keychain prompt.
security import "$WORK/key.pem" -k "$KEYCHAIN" -t priv -f openssl -T /usr/bin/codesign >/dev/null
security import "$WORK/cert.pem" -k "$KEYCHAIN" -t cert -f pemseq >/dev/null

security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null
echo "Created \"$NAME\" in the login keychain. Rebuild with scripts/build-app.sh."
