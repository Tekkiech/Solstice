#!/bin/sh
# Makes the self-signed code-signing certificate that releases are signed with, keeps a copy outside the
# repo, and stores it as the GitHub Actions secrets SIGNING_P12_BASE64 and SIGNING_P12_PASSWORD (needs gh,
# logged in, and the repository on GitHub). Run once.
#   scripts/make-signing-cert.sh [backup folder]     default ~/HorizonGlass-signing
#
# Every release must be signed with the same certificate: it is the app's identity. A new one makes the
# in-app updater refuse the release and makes macOS ask again for any folder the user allowed.
set -eu
REPO=$(cd "$(dirname "$0")/.." && pwd)
DIR=${1:-$HOME/HorizonGlass-signing}
OPENSSL=/usr/bin/openssl  # LibreSSL: its .p12 files import with `security`

if [ -e "$DIR/HorizonGlass.p12" ]; then
    echo "$DIR/HorizonGlass.p12 already exists. Replacing it would change the app's identity; not doing that."
    echo "To store the existing one as secrets again:"
    echo "  base64 -i \"$DIR/HorizonGlass.p12\" | gh secret set SIGNING_P12_BASE64"
    echo "  tr -d '\\n' < \"$DIR/password.txt\" | gh secret set SIGNING_P12_PASSWORD"
    exit 1
fi

# The backup may live elsewhere (a password manager), so GitHub is the record of whether a certificate
# exists. Stop if gh cannot say.
cd "$REPO"
SECRETS=$(gh secret list) || { echo "gh secret list failed; not making a certificate. Is the repository on GitHub yet?"; exit 1; }
if echo "$SECRETS" | grep -q '^SIGNING_P12_BASE64'; then
    echo "The repository already has a signing certificate (SIGNING_P12_BASE64). A new one would change the"
    echo "app's identity: every user would have to install the next release by hand. Restore the existing"
    echo "one from its backup instead. To replace it anyway, first run"
    echo "  gh secret delete SIGNING_P12_BASE64 && gh secret delete SIGNING_P12_PASSWORD"
    exit 1
fi

umask 077
mkdir -p "$DIR"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP:?}"' EXIT
cat > "$TMP/cert.cnf" <<'CNF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = HorizonGlass
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
CNF
$OPENSSL req -x509 -newkey rsa:3072 -nodes -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
    -days 7300 -config "$TMP/cert.cnf" 2>/dev/null
$OPENSSL rand -hex 24 > "$DIR/password.txt"
$OPENSSL pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name HorizonGlass \
    -out "$DIR/HorizonGlass.p12" -passout file:"$DIR/password.txt"

base64 -i "$DIR/HorizonGlass.p12" | gh secret set SIGNING_P12_BASE64
tr -d '\n' < "$DIR/password.txt" | gh secret set SIGNING_P12_PASSWORD

SHA1=$($OPENSSL x509 -in "$TMP/cert.pem" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d :)
cat <<END

Certificate CN=HorizonGlass, valid 20 years, SHA-1 $SHA1
The GitHub secrets SIGNING_P12_BASE64 and SIGNING_P12_PASSWORD are set. They cannot be read back, so keep
a copy in your password manager:
  1. base64 -i "$DIR/HorizonGlass.p12" | pbcopy     paste it into a secure note
  2. pbcopy < "$DIR/password.txt"                   paste it into the same note
  3. Copy the base64 text back out of the note and compare. These two lines must match:
       pbpaste | base64 --decode | shasum -a 256
       shasum -a 256 < "$DIR/HorizonGlass.p12"
  4. rm -r "$DIR"
END
