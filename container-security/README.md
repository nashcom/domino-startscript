# Domino container security

[compose.yml](compose.yml) is a hardened run-time example for a Domino container: read-only root file system and only
two capabilities.

The documentation is in [docs/container-security.md](../docs/container-security.md), also published on
[GitHub Pages](https://nashcom.github.io/domino-startscript/container-security/). It covers building, running and
operating Domino containers securely, and describes how far these settings were tested.

## Quick start

Create a `.env` file in this directory:

```
CONTAINER_IMAGE=hclcom/domino:latest
CONTAINER_HOSTNAME=domino.example.com
```

Then:

```bash
docker compose up -d
```

`latest` is for a first try. For production use a tested image by digest or by a tag which you control.

The volume is `domino_local`, the same name as in the `docker-compose.yml` of this project. If it exists already, the
container uses it with its server data.

A new server needs a setup. To do it in the browser, see
[First setup in the browser](../docs/container-security.md#first-setup-in-the-browser). Do this only on a trusted
network and with a password.
