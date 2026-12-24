# homeserver

[English](README.md) · **Español**

Configuración de mi servidor doméstico con Debian 13, Docker y Dokploy.

Este repositorio solo guarda **configuración**:

- archivos `docker-compose.yml` / `compose.yaml`
- archivos `Dockerfile`
- plantillas `.env.example` (solo los nombres de las variables, sin valores)
- algunas capturas de pantalla censuradas en `docs/images/`

Nunca guarda datos, volúmenes, bases de datos, archivos `.env` reales, secretos, claves ni direcciones IP.
El `.gitignore` es una lista blanca estricta: se ignora todo lo que no esté permitido de forma explícita.

![Panel de Homarr](docs/images/homarr.png)

Más capturas en [docs/screenshots.md](docs/screenshots.md) (en inglés).

## Estructura

```
stacks/
  <nombre-del-stack>/
    docker-compose.yml
    Dockerfile            (si existe)
    .env.example
docs/
scripts/
```

Cada carpeta de `stacks/` es una copia de la configuración de un stack del servidor.
Los archivos en uso se quedan en su sitio en el servidor; este repositorio es una copia versionada.

## Direcciones de red

Las direcciones fijas de la red local, del router o de Tailscale se sustituyen por variables de entorno
(por ejemplo, `${LAN_IP}`, `${TS_IP}`). Sus valores reales solo están en los archivos `.env`
del servidor, que nunca se incluyen en los commits.

## Sincronización

Manual y bajo demanda: exportar la configuración desde el servidor, revisarla, hacer commit y push.
No hay ningún proceso de sincronización automático ni permanente.

## Restauración

1. Clonar el repositorio.
2. En cada stack, copiar `.env.example` a `.env` y rellenar los valores.
3. Ejecutar `docker compose up -d` (o volver a desplegar desde Dokploy).
