# =============================================================================
# CoCo POC: switch every hop to HTTPS with ONE self-signed certificate
# (copy and paste one command at a time, not meant to run as a script)
#
#   browser -> frontend (8081)            stays plain http (on purpose)
#   frontend -> confapp (8080) -> cdhmock (8006)
#            -> kbs-client -> Trustee KBS (8090)      these hops are https
#   (KBS -> AS -> RVPS stay plain inside Docker, they never leave the Docker network)
#
# <COMPOSE_DIR> = folder with docker-compose.yml, kbs/ and kbs-client
# <APPS_DIR>    = folder holding cdhmock/, confapp/ and frontend/
# =============================================================================


# ----------------------------- A. ON THE LAPTOP (push the changed files) -----

# files changed (replace the old ones in your repo):
#   frontend/frontend.py      confapp/confapp.py      cdhmock/cdhmock.py
#   <COMPOSE_DIR>/kbs/config/docker-compose/kbs-config.toml
# NOT changed: docker-compose.yml (the cert goes in a folder it already mounts), index.html

# keep the generated cert and key out of git
echo 'poc-tls-*.pem' >> <COMPOSE_DIR>/kbs/config/docker-compose/.gitignore

# commit and push
git add -A && git commit -m "POC: https everywhere" && git push


# ----------------------------- B. IN ENV2: CREATE THE CERTIFICATE (once) -----

# get the changed files
git pull

# go to the folder that KBS already mounts
cd <COMPOSE_DIR>/kbs/config/docker-compose

# make ONE self-signed cert + key, valid 1 year, for localhost and 127.0.0.1
openssl req -x509 -nodes -days 365 -newkey rsa:2048 -keyout poc-tls-key.pem -out poc-tls-cert.pem -subj "/CN=localhost" -addext "subjectAltName=DNS:localhost,IP:127.0.0.1"

# if env2 has no openssl, use the openssl image you already pulled instead of the line above:
# docker run --rm -v "$PWD":/w -w /w nerdysrisha/trustee-openssl:v1 req -x509 -nodes -days 365 -newkey rsa:2048 -keyout poc-tls-key.pem -out poc-tls-cert.pem -subj "/CN=localhost" -addext "subjectAltName=DNS:localhost,IP:127.0.0.1"

# let the KBS container read both files
chmod 644 poc-tls-key.pem poc-tls-cert.pem

# check the SAN shows DNS:localhost, IP Address:127.0.0.1
openssl x509 -in poc-tls-cert.pem -noout -ext subjectAltName


# ----------------------------- C. IN EVERY TERMINAL (run these first) --------

# skip the proxy for local calls
export NO_PROXY=127.0.0.1,localhost no_proxy=127.0.0.1,localhost

# point everything at the one cert (TLS_CERT/TLS_KEY = what a server shows, CA_FILE = what a client trusts)
export CERT_DIR=<COMPOSE_DIR>/kbs/config/docker-compose
export TLS_CERT=$CERT_DIR/poc-tls-cert.pem TLS_KEY=$CERT_DIR/poc-tls-key.pem CA_FILE=$CERT_DIR/poc-tls-cert.pem


# ----------------------------- STEP 1: RESTART TRUSTEE WITH HTTPS ------------

# KBS reads the new kbs-config.toml (insecure_http = false + cert paths) on restart
cd <COMPOSE_DIR>
docker compose restart kbs && sleep 5 && docker compose ps

# check KBS over https (expect HTTP 401, same as before but now over TLS)
curl --cacert $CA_FILE -s -o /dev/null -w 'HTTP %{http_code}\n' -X POST https://127.0.0.1:8090/kbs/v0/attest

# if that fails, look at KBS's own error (cert path or permission problems show here)
# docker compose logs kbs | tail -20


# ----------------------------- STEP 2: RELOAD SECRET + POLICIES --------------
# same as before, but https:// and --cert-file after --url. Stay in <COMPOSE_DIR>.

printf 'some-test-secret\n' > /tmp/key1
./kbs-client --url https://127.0.0.1:8090 --cert-file $CA_FILE config set-resource --path default/kbsres1/key1 --resource-file /tmp/key1

printf 'package policy\ndefault allow = true\n' > /tmp/res-policy.rego
./kbs-client --url https://127.0.0.1:8090 --cert-file $CA_FILE config set-resource-policy --policy-file /tmp/res-policy.rego

printf 'package policy\nimport rego.v1\ndefault allow := true\n' > /tmp/att-policy.rego
./kbs-client --url https://127.0.0.1:8090 --cert-file $CA_FILE config set-attestation-policy --policy-file /tmp/att-policy.rego

# read it back (expect: some-test-secret)
./kbs-client --url https://127.0.0.1:8090 --cert-file $CA_FILE get-resource --path default/kbsres1/key1 2>/dev/null | base64 -d


# ----------------------------- STEP 3: CDHMOCK (terminal T2) -----------------

cd <APPS_DIR>/cdhmock

# serves https on 8006 (TLS_CERT/TLS_KEY) and asks Trustee over https (TRUSTEE_URL + CA_FILE), leave it running
TRUSTEE_URL=https://127.0.0.1:8090 KBS_CLIENT=<COMPOSE_DIR>/kbs-client MOCK_MODE=ok python3 cdhmock.py

# check from a spare terminal (expect: some-test-secret)
curl --cacert $CA_FILE -s https://127.0.0.1:8006/cdh/resource/default/kbsres1/key1


# ----------------------------- STEP 4: CONFAPP (terminal T1) -----------------

cd <APPS_DIR>/confapp

# serves https on 8080 and calls cdhmock over https, leave it running
CDH_BASE_URL=https://127.0.0.1:8006 python3 confapp.py

# encrypt "Hello" (copy the "result" text)
curl --cacert $CA_FILE -s -X POST https://127.0.0.1:8080/api/v1/encrypt -H 'Content-Type: application/json' -d '{"message":"Hello"}'

# decrypt it back (replace PASTE_HERE; expect: Hello)
curl --cacert $CA_FILE -s -X POST https://127.0.0.1:8080/api/v1/decrypt -H 'Content-Type: application/json' -d '{"ciphertext":"PASTE_HERE"}'


# ----------------------------- STEP 5: FRONTEND (terminal T3) ----------------

cd <APPS_DIR>/frontend

# the page itself stays plain http, the call to confapp is https (trusts CA_FILE), leave it running
APP1_BASE_URL=https://127.0.0.1:8080 PORT=8081 python3 frontend.py

# open the page exactly as before: VS Code Ports tab -> port 8081 -> open the URL (ends with /http/8081/)
# no certificate warning in the browser, nothing else to change


# ----------------------------- GO BACK TO PLAIN HTTP (rollback) --------------

# 1. in kbs-config.toml set: insecure_http = true  (the private_key / certificate lines can stay)
# 2. then: cd <COMPOSE_DIR> && docker compose restart kbs
# 3. in each terminal: unset TLS_CERT TLS_KEY CA_FILE
# 4. start cdhmock, confapp, frontend with http:// values as before (no TLS vars, no CDH_BASE_URL, APP1_BASE_URL=http://127.0.0.1:8080)
# 5. kbs-client back to: --url http://127.0.0.1:8090 (no --cert-file)


# ----------------------------- IF SOMETHING FAILS ----------------------------

# curl: (60) SSL certificate problem  -> forgot --cacert $CA_FILE, or CA_FILE not exported in this terminal
# curl: (35) wrong version number     -> you used https:// against a plain http port (or the other way round)
# KBS keeps restarting / no answer    -> docker compose logs kbs | tail -20 ; check poc-tls-*.pem exist and chmod 644
# cdhmock says "trustee error"        -> CA_FILE not exported in the cdhmock terminal, or TRUSTEE_URL still http://
# confapp says cdh_unreachable        -> CDH_BASE_URL still http://, or CA_FILE missing in the confapp terminal
# frontend says "App 1 is not responding" -> APP1_BASE_URL still http://, or CA_FILE missing in the frontend terminal
# cert expired (after 1 year)         -> redo section B, then restart KBS

# ----------------------------- NOTES -----------------------------------------

# one cert is used for every server and trusted by every client; fine for a POC, never for production
# the key file is world-readable (chmod 644) only so the KBS container can read it, POC only
# in the real CVM: CDH is plain http on localhost and Trustee gets a proper certificate, so the cdhmock https hop is POC-only
# the cert files are in .gitignore, each environment generates its own
