#!/usr/bin/env bash
# construire.sh : recompile le nginx d'Ubuntu (sources Ubuntu, correctifs de sécurité compris)
# avec OpenSSL 3.5 intégré, pour négocier l'échange de clés hybride post-quantique X25519MLKEM768.
#
# Usage :
#   ./construire.sh               # télécharge, vérifie, applique les correctifs Ubuntu, compile (rien n'est installé)
#   sudo ./construire.sh --installer   # idem, puis installe le binaire dans $PREFIXE/sbin/nginx (ancien binaire sauvegardé)
#
# Variables (facultatives) :
#   NGINX_DEB_VERSION  version du paquet Ubuntu à reconstruire (défaut : celle du paquet nginx installé)
#   OPENSSL_VERSION    version d'OpenSSL 3.5.x (défaut : 3.5.10)
#   SERIE              série Ubuntu (défaut : celle du système, par exemple noble)
#   PREFIXE            dossier d'installation du binaire (défaut : /opt/nginx-pq)
#   TRAVAIL            dossier de compilation (défaut : ./construction)
#   MIROIR             miroir Ubuntu (défaut : http://security.ubuntu.com/ubuntu ; l'intégrité est vérifiée
#                      par la signature de l'archive, pas par le transport)
#
# Licence MIT, post-quantique.fr.
set -euo pipefail

OPENSSL_VERSION=${OPENSSL_VERSION:-3.5.10}
SERIE=${SERIE:-$(. /etc/os-release && echo "${VERSION_CODENAME:-}")}
PREFIXE=${PREFIXE:-/opt/nginx-pq}
TRAVAIL=${TRAVAIL:-$PWD/construction}
MIROIR=${MIROIR:-http://security.ubuntu.com/ubuntu}
TROUSSEAU=${TROUSSEAU:-/usr/share/keyrings/ubuntu-archive-keyring.gpg}
INSTALLER=0
[ "${1:-}" = "--installer" ] && INSTALLER=1

die() { echo "ERREUR : $*" >&2; exit 1; }
etape() { echo; echo "==> $*"; }

for outil in curl gpgv sha256sum tar xz patch make cc perl zcat awk; do
  command -v "$outil" >/dev/null || die "outil manquant : $outil (apt install build-essential curl gpgv xz-utils patch)"
done
[ -n "$SERIE" ] || die "série Ubuntu inconnue : définissez SERIE (par exemple noble)"
[ -r "$TROUSSEAU" ] || die "trousseau introuvable : $TROUSSEAU (paquet ubuntu-keyring)"
for entete in /usr/include/pcre2.h /usr/include/zlib.h; do
  [ -r "$entete" ] || die "en-tête manquant : $entete (apt install libpcre2-dev zlib1g-dev)"
done

if [ -z "${NGINX_DEB_VERSION:-}" ]; then
  NGINX_DEB_VERSION=$(dpkg-query -W -f='${Version}' nginx 2>/dev/null || true)
  [ -n "$NGINX_DEB_VERSION" ] || die "paquet nginx non installé : définissez NGINX_DEB_VERSION (par exemple 1.24.0-2ubuntu7.21)"
fi
NGINX_AMONT=${NGINX_DEB_VERSION%%-*}
echo "nginx Ubuntu $NGINX_DEB_VERSION (série $SERIE) + OpenSSL $OPENSSL_VERSION"

mkdir -p "$TRAVAIL/telechargements"
cd "$TRAVAIL/telechargements"

# 1. Sources Ubuntu de nginx : InRelease signé -> Sources.gz -> empreintes SHA-256 des fichiers source.
etape "Recherche des sources Ubuntu de nginx $NGINX_DEB_VERSION"
trouve=""
for poche in "$SERIE-security" "$SERIE-updates" "$SERIE"; do
  rm -f InRelease Sources.gz
  curl -fsSL -o InRelease "$MIROIR/dists/$poche/InRelease" || continue
  gpgv --keyring "$TROUSSEAU" InRelease 2>/dev/null || die "signature InRelease invalide pour $poche"
  empreinte=$(awk '/^SHA256:/{s=1;next} /^[A-Za-z]/{s=0} s&&$3=="main/source/Sources.gz"{print $1}' InRelease)
  [ -n "$empreinte" ] || continue
  curl -fsSL -o Sources.gz "$MIROIR/dists/$poche/main/source/Sources.gz"
  echo "$empreinte  Sources.gz" | sha256sum -c --quiet - || die "empreinte de Sources.gz invalide ($poche)"
  zcat Sources.gz | awk -v v="$NGINX_DEB_VERSION" '
    /^Package: /{p=($2=="nginx")} p&&/^Version: /{ok=($2==v)} p&&/^Directory: /{d=$2}
    p&&/^Checksums-Sha256:/{c=1;next} p&&c&&/^ /{l[n++]=$1"  "$3; next} p&&c{c=0}
    /^$/{ if(p&&ok){print "DIR " d; for(i=0;i<n;i++) print l[i]} p=0;ok=0;n=0 }' > nginx.sha256.tmp
  if grep -q '^DIR ' nginx.sha256.tmp; then trouve=$poche; break; fi
done
[ -n "$trouve" ] || die "version $NGINX_DEB_VERSION introuvable dans $SERIE-security, $SERIE-updates, $SERIE"
repertoire=$(sed -n 's/^DIR //p' nginx.sha256.tmp)
grep -v '^DIR ' nginx.sha256.tmp > nginx.sha256
echo "trouvée dans $trouve ($repertoire), signature de l'archive Ubuntu vérifiée"
while read -r _ fichier; do
  [ -f "$fichier" ] || curl -fsSL -o "$fichier" "$MIROIR/$repertoire/$fichier"
done < nginx.sha256
sha256sum -c nginx.sha256

# 2. OpenSSL : archive officielle + empreinte publiée.
etape "Téléchargement d'OpenSSL $OPENSSL_VERSION"
base="https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VERSION"
[ -f "openssl-$OPENSSL_VERSION.tar.gz" ] || curl -fsSL -o "openssl-$OPENSSL_VERSION.tar.gz" "$base/openssl-$OPENSSL_VERSION.tar.gz"
curl -fsSL -o "openssl-$OPENSSL_VERSION.tar.gz.sha256" "$base/openssl-$OPENSSL_VERSION.tar.gz.sha256"
echo "$(awk '{print $1}' "openssl-$OPENSSL_VERSION.tar.gz.sha256")  openssl-$OPENSSL_VERSION.tar.gz" | sha256sum -c -
echo "(la signature OpenPGP openssl-$OPENSSL_VERSION.tar.gz.asc est publiée au même endroit : vérifiez-la avec les clés listées sur https://openssl-library.org/source/)"

# 3. Extraction et correctifs Ubuntu.
etape "Extraction et application des correctifs Ubuntu"
cd "$TRAVAIL"
rm -rf "nginx-$NGINX_AMONT" "openssl-$OPENSSL_VERSION"
tar xzf "telechargements/openssl-$OPENSSL_VERSION.tar.gz"
tar xzf "telechargements/nginx_$NGINX_AMONT.orig.tar.gz"
tar xJf telechargements/nginx_"$NGINX_DEB_VERSION".debian.tar.xz -C "nginx-$NGINX_AMONT"
cd "nginx-$NGINX_AMONT"
n=0
while read -r correctif _; do
  case "$correctif" in ''|\#*) continue;; esac
  patch -p1 -s -N < "debian/patches/$correctif" || die "échec du correctif $correctif"
  n=$((n+1))
done < debian/patches/series
echo "$n correctifs Ubuntu appliqués"

# 4. Configuration : options du paquet Ubuntu (chemins identiques), modules compilés en statique,
#    sans le proxy de messagerie ni les modules dynamiques (liés à l'OpenSSL du système).
etape "Configuration"
./configure \
  --prefix=/usr/share/nginx --sbin-path="$PREFIXE/sbin/nginx" --conf-path=/etc/nginx/nginx.conf \
  --http-log-path=/var/log/nginx/access.log --error-log-path=stderr --lock-path=/var/lock/nginx.lock \
  --pid-path=/run/nginx.pid --modules-path=/usr/lib/nginx/modules \
  --http-client-body-temp-path=/var/lib/nginx/body --http-fastcgi-temp-path=/var/lib/nginx/fastcgi \
  --http-proxy-temp-path=/var/lib/nginx/proxy --http-scgi-temp-path=/var/lib/nginx/scgi \
  --http-uwsgi-temp-path=/var/lib/nginx/uwsgi \
  --with-compat --with-pcre-jit --with-threads \
  --with-http_ssl_module --with-http_v2_module --with-http_stub_status_module --with-http_realip_module \
  --with-http_auth_request_module --with-http_dav_module --with-http_slice_module --with-http_addition_module \
  --with-http_gunzip_module --with-http_gzip_static_module --with-http_mp4_module --with-http_flv_module \
  --with-http_random_index_module --with-http_secure_link_module --with-http_sub_module \
  --with-stream --with-stream_ssl_module --with-stream_ssl_preread_module --with-stream_realip_module \
  --with-openssl="$TRAVAIL/openssl-$OPENSSL_VERSION" --with-openssl-opt='no-tests no-docs' \
  --with-cc-opt='-g -O2 -fstack-protector-strong -fstack-clash-protection -D_FORTIFY_SOURCE=3 -fPIE -Wformat -Werror=format-security' \
  --with-ld-opt='-Wl,-z,relro -Wl,-z,now -pie' > ../configure.log 2>&1 || { tail -20 ../configure.log; die "configure a échoué (voir $TRAVAIL/configure.log)"; }

etape "Compilation (quelques minutes)"
make -j"$(nproc)" > ../make.log 2>&1 || { tail -20 ../make.log; die "make a échoué (voir $TRAVAIL/make.log)"; }
./objs/nginx -V 2>&1 | sed -n 1,3p
./objs/nginx -V 2>&1 | grep -q "OpenSSL $OPENSSL_VERSION" || die "le binaire n'est pas lié à OpenSSL $OPENSSL_VERSION"

if [ "$INSTALLER" = 0 ]; then
  echo
  echo "Binaire prêt : $TRAVAIL/nginx-$NGINX_AMONT/objs/nginx (rien n'a été installé)."
  echo "Testez la configuration : sudo $TRAVAIL/nginx-$NGINX_AMONT/objs/nginx -t"
  echo "Puis installez : sudo $0 --installer"
  exit 0
fi

# 5. Installation : test de la configuration avec le nouveau binaire, sauvegarde, remplacement.
etape "Installation dans $PREFIXE"
[ "$(id -u)" = 0 ] || die "--installer doit être lancé avec sudo"
./objs/nginx -t || die "la configuration actuelle est refusée par le nouveau binaire : rien n'a été installé"
install -d "$PREFIXE/sbin"
if [ -f "$PREFIXE/sbin/nginx" ]; then
  cp -p "$PREFIXE/sbin/nginx" "$PREFIXE/sbin/nginx.precedent"
  echo "ancien binaire sauvegardé : $PREFIXE/sbin/nginx.precedent"
fi
install -m 755 objs/nginx "$PREFIXE/sbin/nginx.nouveau"
mv -f "$PREFIXE/sbin/nginx.nouveau" "$PREFIXE/sbin/nginx"
printf 'source=ubuntu nginx %s (%s correctifs)\nopenssl=%s\nconstruit=%s\n' \
  "$NGINX_DEB_VERSION" "$n" "$OPENSSL_VERSION" "$(date -u +%Y-%m-%d)" > "$PREFIXE/BUILD-INFO"
cat "$PREFIXE/BUILD-INFO"
echo
echo "Étapes suivantes (voir README) :"
echo "  1. installer le drop-in systemd (systemd/pq-openssl35.conf) puis : systemctl daemon-reload"
echo "  2. ajouter ssl_ecdh_curve (nginx/pq-tls.conf) ; tester : $PREFIXE/sbin/nginx -t"
echo "  3. systemctl restart nginx ; vérifier avec ./verifier.sh votre-domaine.fr"
