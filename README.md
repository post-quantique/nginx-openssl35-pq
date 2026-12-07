# nginx + OpenSSL 3.5 : activer l'échange de clés post-quantique sur Ubuntu 24.04

Recette reproductible pour qu'un serveur **nginx d'Ubuntu 24.04 LTS** négocie l'échange de clés hybride post-quantique **X25519MLKEM768** (X25519 + ML-KEM-768, FIPS 203, RFC 10024), celui que Chrome, Firefox, Edge et Safari proposent par défaut.

C'est la méthode appliquée sur le serveur de [post-quantique.fr](https://post-quantique.fr/) et [cbom.fr](https://cbom.fr/). Vérifiez vous-même : `./verifier.sh post-quantique.fr`.

## Pourquoi recompiler ?

Le nginx d'Ubuntu 24.04 est lié à l'OpenSSL du système (3.0), qui ne connaît pas X25519MLKEM768. Le groupe est disponible, et proposé par défaut, à partir d'OpenSSL 3.5. Si votre distribution fournit déjà nginx lié à OpenSSL 3.5 ou plus récent (`nginx -V 2>&1 | grep -i openssl`), **n'utilisez pas cette recette** : ajoutez seulement la directive `ssl_ecdh_curve` ci-dessous.

Les certificats ne changent pas : l'échange de clés et le certificat sont indépendants, et la WebPKI publique n'émet pas de certificat post-quantique fin 2026.

## ⚠ Le piège à éviter : partir du tarball nginx.org

Ne recompilez pas à partir de l'archive `nginx-1.24.0.tar.gz` de nginx.org : la version 1.24.0 d'Ubuntu contient des dizaines de **correctifs de sécurité rétroportés** (45 pour `1.24.0-2ubuntu7.21`, dont les failles HTTP/2 de novembre 2026). Un binaire compilé depuis l'archive amont est vulnérable même si `apt` affiche un paquet à jour.

`construire.sh` part donc des **sources du paquet Ubuntu** :

1. `InRelease` de l'archive Ubuntu, vérifié avec `gpgv` et le trousseau `ubuntu-archive-keyring` ;
2. `Sources.gz` vérifié par son empreinte SHA-256 signée ;
3. sources de nginx (`.orig.tar.gz`, `.debian.tar.xz`, `.dsc`) vérifiées par leurs empreintes ;
4. application de tous les correctifs de `debian/patches/series` ;
5. OpenSSL 3.5.x officiel, vérifié par son empreinte SHA-256 publiée ;
6. compilation avec les options du paquet Ubuntu (mêmes chemins), durcie (`-fstack-protector-strong`, `_FORTIFY_SOURCE=3`, PIE, RELRO complet), modules `stream` compilés en statique, **sans** le proxy de messagerie ni les modules dynamiques.

## Utilisation

```bash
sudo apt install build-essential curl gpgv xz-utils patch libpcre2-dev zlib1g-dev ubuntu-keyring
git clone https://github.com/post-quantique/nginx-openssl35-pq.git && cd nginx-openssl35-pq

./construire.sh                     # télécharge, vérifie, compile : rien n'est installé
sudo construction/nginx-1.24.0/objs/nginx -t   # la configuration actuelle passe-t-elle ?
sudo ./construire.sh --installer    # installe /opt/nginx-pq/sbin/nginx (ancien binaire sauvegardé)

sudo cp systemd/pq-openssl35.conf /etc/systemd/system/nginx.service.d/   # créer le dossier au besoin
sudo cp nginx/pq-tls.conf /etc/nginx/conf.d/
sudo /opt/nginx-pq/sbin/nginx -t && sudo systemctl daemon-reload && sudo systemctl restart nginx
./verifier.sh votre-domaine.fr      # OpenSSL 3.5 requis côté client (variable OPENSSL)
```

Variables utiles : `NGINX_DEB_VERSION` (par défaut, la version du paquet installé), `OPENSSL_VERSION` (par défaut 3.5.10), `PREFIXE` (par défaut `/opt/nginx-pq`), `MIROIR`.

Le paquet nginx d'Ubuntu reste installé (configuration, journaux, logrotate, utilisateur `www-data`) ; seul le binaire lancé par systemd change. Si `/etc/nginx/modules-enabled/` charge des modules dynamiques d'Ubuntu (`libnginx-mod-*`), retirez-les : ils sont liés à l'OpenSSL du système.

## Configuration

`nginx/pq-tls.conf` (niveau `http`, donc tous les sites) :

```nginx
ssl_ecdh_curve X25519MLKEM768:X25519:prime256v1:secp384r1;
```

Les groupes classiques restent proposés aux clients anciens. Un bloc `server` qui fixe sa propre `ssl_ecdh_curve` garde son réglage. Le `/usr/sbin/nginx` d'Ubuntu refuse cette directive : testez toujours avec `/opt/nginx-pq/sbin/nginx -t`.

## Maintenance : apt ne met plus ce binaire à jour

C'est le prix de la recette. **À chaque avis de sécurité Ubuntu (USN) sur nginx ou OpenSSL 3.5**, relancez `construire.sh --installer` : il prend la nouvelle version du paquet installé (`apt upgrade` d'abord), réapplique les correctifs et recompile. Abonnez-vous aux avis : https://ubuntu.com/security/notices (nginx) et https://openssl-library.org/news/vulnerabilities/ (OpenSSL). Le fichier `/opt/nginx-pq/BUILD-INFO` indique la version source et la version d'OpenSSL du binaire en service : comparez-le à `dpkg -l nginx`.

## Retour arrière

```bash
sudo rm /etc/systemd/system/nginx.service.d/pq-openssl35.conf /etc/nginx/conf.d/pq-tls.conf
sudo systemctl daemon-reload && sudo systemctl restart nginx
```

Le nginx d'origine d'Ubuntu reprend la main, sans échange de clés post-quantique.

## Vérifier le résultat

- `./verifier.sh exemple.fr` ou `openssl s_client -connect exemple.fr:443 -groups X25519MLKEM768 </dev/null 2>/dev/null | grep -i group` (OpenSSL 3.5+) : « Negotiated TLS1.3 group: X25519MLKEM768 ».
- Chrome ou Edge : outils de développement (F12), onglet Sécurité.
- Diagnostic en ligne gratuit, qui lit le groupe réellement négocié : https://post-quantique.fr/diagnostic-post-quantique/

Guide complet (nginx, Apache, HAProxy, Caddy, IIS, OpenSSH, Postfix) : https://post-quantique.fr/activer-x25519mlkem768/

## Limites

Recette testée sur Ubuntu 24.04 LTS (noble), nginx `1.24.0-2ubuntu7.21`, OpenSSL 3.5.10, en décembre 2026. Elle ne couvre pas HTTP/3 (QUIC) ni les modules tiers. Lisez le script avant de l'exécuter avec `sudo`.

## À propos

Maintenu par [post-quantique.fr](https://post-quantique.fr/) — diagnostic, inventaire cryptographique (CBOM) et migration post-quantique. Activation à distance avec plan de retour arrière : https://post-quantique.fr/offres/activation-tls-hybride/. Contact : contact@post-quantique.fr. Licence MIT.

## English summary

A reproducible recipe to make Ubuntu 24.04's nginx negotiate hybrid post-quantum key exchange (X25519MLKEM768) by rebuilding it with OpenSSL 3.5. It starts from the **Ubuntu source package** (signature-verified, all Ubuntu security patches applied), not from the nginx.org tarball, which lacks the backported fixes. Includes a systemd drop-in, the `ssl_ecdh_curve` snippet, a rollback procedure and a verification script. apt no longer updates the rebuilt binary: rebuild on every nginx/OpenSSL security notice.
