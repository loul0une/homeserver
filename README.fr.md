<p align="right"><a href="README.md"><img src="https://img.shields.io/badge/EN-30363d?style=flat-square" alt="EN"/></a> <a href="README.fr.md"><img src="https://img.shields.io/badge/FR-238636?style=flat-square" alt="FR"/></a> <a href="README.es.md"><img src="https://img.shields.io/badge/ES-30363d?style=flat-square" alt="ES"/></a></p>

# homeserver

Configuration de mon serveur personnel sous Debian 13, avec Docker et Dokploy.

<p align="center"><img src="docs/images/homelab-fr.svg" alt="Schéma de mon homelab : Seerr, Sonarr/Radarr, Prowlarr, qBittorrent + VPN, Jellyfin, Telegram, Homarr, Beszel, WUD, Vaultwarden, Project Zomboid, Tailscale" width="100%"/></p>

Ce dépôt ne contient que de la **configuration** :

- des fichiers `docker-compose.yml` / `compose.yaml`
- des `Dockerfile`
- des modèles `.env.example` (noms des variables seulement, sans valeurs)
- un schéma et quelques captures d'écran masquées dans `docs/images/`

Il ne contient jamais de données, volumes, bases de données, vrais fichiers `.env`, secrets, clés ou adresses IP.
Le `.gitignore` est une liste blanche stricte : tout ce qui n'est pas explicitement autorisé est ignoré.

![Tableau de bord Homarr](docs/images/homarr.png)

Autres captures dans [docs/screenshots.md](docs/screenshots.md) (en anglais).

## Organisation

```
stacks/
  <nom-de-la-stack>/
    docker-compose.yml
    Dockerfile            (s'il existe)
    .env.example
docs/
scripts/
```

Chaque dossier de `stacks/` est une copie de la configuration d'une stack du serveur.
Les fichiers en service restent à leur place sur le serveur ; ce dépôt en est une copie versionnée.

## Adresses réseau

Les adresses en dur du réseau local, de la box ou de Tailscale sont remplacées par des variables d'environnement
(par exemple `${LAN_IP}`, `${TS_IP}`). Leurs vraies valeurs ne se trouvent que dans les fichiers `.env`
du serveur, qui ne sont jamais commités.

## Synchronisation

Manuelle, à la demande : exporter la configuration depuis le serveur, relire, commiter, pousser.
Il n'y a aucune synchronisation automatique ou permanente.

## Restauration

1. Cloner le dépôt.
2. Pour chaque stack, copier `.env.example` en `.env` et remplir les valeurs.
3. Lancer `docker compose up -d` (ou redéployer depuis Dokploy).
