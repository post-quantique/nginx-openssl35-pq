#!/usr/bin/env bash
# verifier.sh : vérifie qu'un serveur négocie X25519MLKEM768 (OpenSSL 3.5 ou plus récent requis).
# Usage : ./verifier.sh exemple.fr [port]      Variable OPENSSL : binaire openssl à utiliser.
# Licence MIT, post-quantique.fr.
set -uo pipefail
hote=${1:?usage : $0 domaine [port]}; port=${2:-443}; ossl=${OPENSSL:-openssl}
v=$("$ossl" version 2>/dev/null | awk '{print $2}')
case "$v" in 3.[5-9]*|3.[1-9][0-9]*|[4-9].*) ;; *) echo "OpenSSL $v : il faut OpenSSL 3.5 ou plus récent (variable OPENSSL)" >&2; exit 2;; esac
essai() {  # $1 = groupes proposés
  "$ossl" s_client -connect "$hote:$port" -servername "$hote" -groups "$1" -tls1_3 </dev/null 2>/dev/null \
    | awk -F': ' '/Negotiated TLS1.3 group/{print $2; exit}'
}
seul=$(essai X25519MLKEM768)
navigateur=$(essai 'X25519MLKEM768:X25519:prime256v1:secp384r1')
echo "Hybride seul (X25519MLKEM768)      : ${seul:-refusé}"
echo "Offre de type navigateur, retenu   : ${navigateur:-échec}"
if [ "$navigateur" = "X25519MLKEM768" ]; then
  echo "OK : $hote:$port négocie l'échange de clés hybride post-quantique."
else
  echo "NON : $hote:$port ne retient pas X25519MLKEM768 face à un navigateur moderne."; exit 1
fi
