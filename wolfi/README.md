# Domino on Wolfi

Builds a [Wolfi](https://github.com/wolfi-dev) based Domino image from an existing Domino container image.
Nothing is installed on Wolfi by the HCL installer: the Domino files are copied over.

This is an experiment and not an HCL supported platform.

## Quick start

Run these in this directory on a Linux shell with Docker.

```bash
./build.sh                          # builds nashcom/domino:wolfi
dominoctl start                     # with your own dominoctl configuration for this image
```

Test each new image from the `testing` directory of the domino-container project:

```bash
./AutomationTest.sh -image=nashcom/domino:wolfi
```

## Files

| File                        | Purpose                                                        |
|:----------------------------|:---------------------------------------------------------------|
| `dockerfile`                | the Wolfi image                                                |
| `install.sh`                | runs in the build: packages, user, Domino files, settings      |
| `build.sh`                  | build, check and show name, time and size. `-help` for options |
| `build.cfg`                 | optional local settings, for example the source image          |
| `compose.yml`               | hardened run-time example                                      |

## The unusual steps and why they are there

### 1. Removing the version pins

```bash
sed -i 's/=.*//' /etc/apk/world && apk update && apk upgrade
```

`/etc/apk/world` lists the packages that were asked for. In the Wolfi base image **every** line has an exact version,
such as `glibc-2.44=2.44-r32`. `apk upgrade` respects those pins and therefore upgrades nothing. In our first build
this left `glibc` findings in the image, although the fixed package was already available.

`sed` removes everything from the `=` on. apk still resolves all dependencies and fails the build if it cannot.

The trade-off: the same dockerfile can produce different package versions on another day. Test the image and ship
that exact image instead of building it again elsewhere.

### 2. The small gdb

`install.sh` also sets `cap_sys_ptrace` on `gdb`, as the Domino image does. Run the container with
`--cap-add=SYS_PTRACE`, else `gdb` does not start.

`gdb !gdb-multiarch` in the package list. Asking for `gdb` alone installs `gdb-multiarch` (147 MiB). Excluding it
selects the plain `gdb` (34 MiB). NSD needs `gdb` for call stacks.

### 3. Packages that are easy to miss

| Package                  | Provides        | Without it                                              |
|:-------------------------|:----------------|:--------------------------------------------------------|
| `util-linux-misc`        | `whereis`       | `nsd.sh` calls itself endlessly                         |
| `posix-libc-utils`       | `locale`        | the start script fails with `locale: command not found` |
| `iproute2`               | `ip`, `ss`      | `nsd.sh` has no network section                         |
| `glibc-locale-en`, `-de` | the two locales | no `en_US.UTF-8` or `de_DE.UTF-8`                       |

To keep the image small:

- Only `en_US.utf8` is kept from `glibc-locale-en`, which carries all English locales. `install.sh` removes the rest.
- `gettext-envsubst` is installed instead of `gettext`. The scripts only use `envsubst`. There is no `iconv`.
- `curl` is not installed. `AutomationTest.sh` installs it in its test container.

The `nsd.sh` problem is a bug in the script: its fallback without `whereis` has `$Rummage $1` instead of
`Rummage $1`.

### 4. One layer: install.sh

The dockerfile runs `install.sh` in one `RUN`, so packages, user, Domino files and settings end up in one layer.
What a `COPY` of the files would not bring along is set up there as well.

- **Image labels:** `build.sh` reads them from the source image and sets them again. The automation test uses them to
  find the Domino version and the add-ons.
- **The `notes` user:** created by `install.sh` with UID and GID 1000, and the open files limit of 80000.
- **Time zone:** `/etc/localtime` points to UTC. Without it Java reported `GMT` in the test.
- **Healthcheck link:** `/domino_docker_healthcheck.sh` is created again.
- **`/etc/issue`:** `nsd.sh` reads it for the operating system name.
- **Add-ons in `/usr/bin`:** `borg`, `nshborg` and `nshmailx` are copied if the source image has them. With Borg,
  `openssh-client` and `fuse3` are installed too.

The source images are only mounted during the build. `cp -a` keeps file owners, modes and the capability of `bindsock`.

## Checking the image

`build.sh` ends with a check, also available with `./build.sh -check`. It lists:

- the user, the capability of `bindsock` and the permissions of `/local`
- missing shared libraries
- missing commands used by the scripts

apk does not know what Domino needs, because Domino is copied in as files. This check and the automation test cover
that gap.

## Settings

| Setting       | Where             | Example                   |
|:--------------|:------------------|:--------------------------|
| Source image  | `build.cfg`       | `DOMINO_IMAGE=...`        |
| Domino locale | `.dominoctl/.env` | `DOMINO_LANG=de_DE.UTF-8` |
| Domino time   | `.dominoctl/.env` | `DOMINO_TZ=Europe/Berlin` |

The `.env` file is part of your dominoctl configuration. After a change there, recreate the container with `dominoctl update -f`.

## Run-time hardening

The general guidance is in [Domino container security](../docs/container-security.md). This section is the Wolfi
example.

`install.sh` removes SUID and SGID from all files. The rest is set when the container is started:

| Setting                | Why                                                                  |
|:-----------------------|:---------------------------------------------------------------------|
| Read-only root         | Domino writes to the volume `/local` and to `/tmp` only              |
| tmpfs for `/tmp`       | Writable and not persistent                                          |
| Volume for `/local`    | All of `/local` has to be writable, not only `/local/notesdata`      |
| Drop all capabilities  | Only the two below are added back                                    |
| `NET_BIND_SERVICE`     | `bindsock` binds ports below 1024                                    |
| `SYS_PTRACE`           | NSD uses `gdb` to write call stacks                                  |

Don't set `no-new-privileges`. It disables file capabilities, which `bindsock` and `gdb` need.

### First start

Set `hostname` in `compose.yml` to your server's host name, then:

```bash
docker compose up -d
```

Or with `docker run`:

```bash
docker run -d --name domino-hardened --hostname domino.example.com --stop-timeout 60 \
  --read-only --tmpfs /tmp \
  --cap-drop ALL --cap-add NET_BIND_SERVICE --cap-add SYS_PTRACE \
  -e DOMSETUP_ENABLED=1 \
  -p 1352:1352 -p 80:80 -p 443:443 \
  -v domino_hardened_local:/local \
  nashcom/domino:wolfi
```

`compose.yml` publishes no ports, so it can run next to another server on the same host. Add `ports` to it for
real use.

Open `https://<hostname>:1352` and fill in the setup page. The certificate is self-signed. Without published ports use
the container's IP address.

The setup page has no login, so do the setup right away and on a trusted network. `DOMSETUP_PASSWORD` adds one for
the user `admin`.

## Vulnerability scan

```bash
docker save -o wolfi.tar nashcom/domino:wolfi
docker run --rm -v "$PWD:/scan" aquasec/trivy:0.77.0 image --input /scan/wolfi.tar --scanners vuln
```

For Wolfi, Trivy only reports vulnerabilities for which a fixed package exists. Do not compare its zero with the
numbers of a distribution where unfixed findings are listed too.
