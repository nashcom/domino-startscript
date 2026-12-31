---
layout: default
title: Domino Container Security
nav_order: 13
description: "Building, running and operating Domino containers securely"
has_children: false
---

# Domino container security

Container hardening by Nash!Com, with the focus on HCL Domino.
It has three sections. Each protects against something the others don't.

| Section                                                             | Question it answers                                  |
|---------------------------------------------------------------------|------------------------------------------------------|
| [Building](#building-secure-containers)                             | What is in the image, and which rights does it have? |
| [Running](#running-containers-securely)                             | Which rights does the running container get?         |
| [Host](#operating-the-container-host-securely)                      | Who can control Docker on the host?                  |

A hardened image does not help if it is started with `--privileged`.
A hardened container does not help if every user on the host can start another one.

## Assumptions

The recommendations and examples assume:

- Docker on Linux, with the daemon running as root
- No user namespace remapping
- Domino runs in the container as the user `notes`, which is not root
- Administrators create the containers and control their configuration

## Checklist for administrators

Everything to do and to avoid. The sections below explain why and how.

### Building the image

**Do**

- Install only what the server needs
- Update the packages of the base image and check that the update really happened
- Run the server as a normal user
- Remove SUID and SGID from all files
- Test the image, scan it for vulnerabilities and ship exactly the image you tested

**Don't**

- Don't add tools because they might be useful one day
- Don't run the server as root

### Running the container

**Do**

- Use a read-only root file system with a tmpfs for `/tmp`
- Drop all capabilities and add back only `NET_BIND_SERVICE` and `SYS_PTRACE`
- Keep the data in a volume mounted to `/local`
- In production, use a tested image by digest or by a tag which you control, not `latest`
- Set `restart: always`, so the server comes back after a host reboot
- Use a trusted certificate
- Run the setup page on a trusted network only, with a password
- Test NSD and your add-ons with these settings before production

**Don't**

- Don't use `--privileged`
- Don't mount `/var/run/docker.sock` into the container
- Don't mount host system paths such as `/` or `/etc`
- Don't set `no-new-privileges` for Domino, `bindsock` and `gdb` would not get their capabilities

### Operating the host

**Do**

- Give every administrator and operator a personal account
- Let administrators use `sudo docker`
- Give operators only exact commands in a `sudo` rule
- Give a shell in the container only to those who administer Domino
- Check that `/etc/sudoers` includes `/etc/sudoers.d`, and check the result with `sudo -l -U <user>`
- Patch the host kernel and Docker
- Check who is in the `docker` group

**Don't**

- Don't add normal users to the `docker` group, it gives them root on the host
- Don't allow a general `docker`, `docker run`, `docker cp` or `docker compose` through `sudo`
- Don't use wildcards in `sudo` rules
- Don't allow `dominoctl` through `sudo`
- Don't offer the Docker API on the network unless you need it
- Don't rely on tools like `ufw` to protect published ports

## Examples

| Example                        | What it shows                                                              |
|--------------------------------|----------------------------------------------------------------------------|
| [compose.yml](https://github.com/nashcom/domino-startscript/blob/main/container-security/compose.yml)     | hardened run-time settings for a Domino container                          |
| [Domino on Wolfi](https://github.com/nashcom/domino-startscript/tree/main/wolfi)   | a hardened image and how to run it. An experiment, not HCL supported       |

## Quick check

Administrators run the `docker` commands on this page with `sudo`.

<!-- {% raw %} -->
```bash
getent group docker                                  # these users are effectively root
docker inspect domino --format 'Privileged={{.HostConfig.Privileged}} ReadOnly={{.HostConfig.ReadonlyRootfs}}'
docker exec domino id                                # should be notes, not root
```
<!-- {% endraw %} -->

## Building secure containers

### Principles

| Principle                  | Why                                                                             |
|----------------------------|---------------------------------------------------------------------------------|
| Start small                | what is not installed can't be used by an attacker and needs no updates         |
| Get the fixed packages     | a base image can pin versions, so an upgrade silently changes nothing           |
| Run as a normal user       | a compromised server is not root                                                |
| No SUID or SGID files      | no program raises its rights this way                                           |
| Capabilities on files      | a program gets the one right it needs, instead of running as root               |
| Check what was built       | missing libraries and commands show up before production                        |
| Ship the image you tested  | the same dockerfile can produce different package versions on another day       |
| Scan for vulnerabilities   | compare only results of distributions which report findings the same way        |

### File capabilities

Two programs get a right which the user `notes` does not have otherwise:

| Program                                   | File capability           | Used for                |
|-------------------------------------------|---------------------------|-------------------------|
| `bindsock`                                | `cap_net_bind_service=ep` | ports below 1024        |
| `gdb` (`gdb.minimal` in the UBI image)    | `cap_sys_ptrace=ep`       | NSD call stacks         |

A file capability only takes effect if the running container allows it, see
[Capabilities](#capabilities).

The UBI based image also has `newuidmap` and `newgidmap` with file capabilities from its base image. Domino does not
need them. With the run-time settings of this guide they can't be started.

### Example: Wolfi

The [Domino on Wolfi](https://github.com/nashcom/domino-startscript/blob/main/wolfi/README.md) image applies these principles. It copies the Domino files from an existing
Domino image onto a [Wolfi](https://github.com/wolfi-dev) base. See [dockerfile](https://github.com/nashcom/domino-startscript/blob/main/wolfi/dockerfile),
[install.sh](https://github.com/nashcom/domino-startscript/blob/main/wolfi/install.sh) and [build.sh](https://github.com/nashcom/domino-startscript/blob/main/wolfi/build.sh).

- There is no `curl` and no `sudo` in the image
- The server runs as `notes` with UID 1000
- The build fails if a SUID or SGID file is left
- `bindsock` and `gdb` have file capabilities
- `./build.sh -check` reports missing libraries and commands. It does not fail the build
- `/local` has the permissions `777`, as in the Domino container project image. Its install script states that mounts
  below `/local` for different users need it

### Not done yet

- The base image of the Wolfi example is used with the tag `latest` and is not pinned by digest
- The image is not signed
- No software bill of materials is attached
- Tighter permissions for `/local` than `777` are not investigated yet. The startup of the container needs to write to
  `/local`, so a change has to be tested with a new server, an existing server and separate mounts

## Running containers securely

Who may control Docker on the host is described in [Host](#operating-the-container-host-securely).

These settings come from the [Domino on Wolfi](https://github.com/nashcom/domino-startscript/blob/main/wolfi/README.md) work. They were also tested with `hclcom/domino`
14.5.1FP2, built with the Domino Container community project on UBI 10 minimal, on Ubuntu 26.04 and Docker 29.10:

- first server setup in the browser
- HTTP, HTTPS, LDAP and NRPC ports listening
- NSD call stacks. `gdb` reports that it can't open `/proc/self/mem`, the stacks are written
- clean shutdown, start and recreation of the container with the data intact

The same checks passed with the [Domino on Wolfi](https://github.com/nashcom/domino-startscript/blob/main/wolfi/README.md) image on Alpine 3.25 and Docker 29.10. This host
has no AppArmor, so seccomp is the only filter of this kind there.

Not tested: mail routing, replication with another server, Traveler and other add-ons, updates and longer operation.

Unlike the Wolfi image, `hclcom/domino` contains `curl` and `su`. Current container project builds remove SUID and SGID
from all files. The image of the test was built before that and still had SGID on `write` and `utempter`.

### Quick start

[compose.yml](https://github.com/nashcom/domino-startscript/blob/main/container-security/compose.yml) has the run-time settings of this guide. Create a `.env` file next to it:

```
CONTAINER_IMAGE=hclcom/domino:latest
CONTAINER_HOSTNAME=domino.example.com
```

Then:

```bash
docker compose up -d
```

`latest` is for a first try. For production use the image which you tested, by digest or by a tag which you control.
A tag like `latest` can point to another image tomorrow.

The volume is `domino_local`, the same name as in the `docker-compose.yml` of this project. If it exists already, the
container uses it with its server data.

The named volume is a starting point. For larger production servers, host directories are recommended, see
[Volumes and bind mounts](#volumes-and-bind-mounts).

The same with `docker run`:

```bash
docker run -d --name domino --hostname domino.example.com --stop-timeout 120 --restart always -e LANG=en_US.UTF-8 \
  --read-only --tmpfs /tmp \
  --cap-drop ALL --cap-add NET_BIND_SERVICE --cap-add SYS_PTRACE \
  -p 1352:1352 -p 80:80 -p 443:443 \
  -v domino_local:/local \
  hclcom/domino:latest
```

### First setup in the browser

A new server needs a setup. The setup page listens on port 1352, which is published on all interfaces of the host.
Do this only on a trusted network, and protect the page with a password.

Add to the `.env` file a password of your own:

```
DOMSETUP_PASSWORD=<your password>
```

and under `environment` in the compose file:

```yaml
      DOMSETUP_ENABLED: "1"
      DOMSETUP_PASSWORD: ${DOMSETUP_PASSWORD}
```

Start the container and open `https://<hostname>:1352`. The user is `admin`.

After the setup, remove both settings and the password from the files and run `docker compose up -d` again. Until then
the password is visible in `docker inspect`. Check that port 1352 no longer shows the setup page.

### Certificates

Use a trusted certificate from the start, especially in production. A self-signed certificate leads to browser
warnings or failures. For example, the page which waits for the server after setup only continues if the browser
trusts the certificate. The [domsetup](https://nashcom.github.io/domino-startscript/domsetup/) setup can take existing certificates. This was not part of
the test.

### What is set when the container starts

| Setting               | Protects against                              | What to know                                   |
|-----------------------|-----------------------------------------------|------------------------------------------------|
| `read_only: true`     | changes to programs and system files          | Domino writes to `/local` and `/tmp`           |
| tmpfs for `/tmp`      | files which survive a restart in `/tmp`       | uses memory                                    |
| Volume for `/local`   | -                                             | all of `/local` has to be writable             |
| `cap_drop: ALL`       | use of rights Domino does not need            | only the two below are added back              |
| `NET_BIND_SERVICE`    | -                                             | `bindsock` binds ports below 1024              |
| `SYS_PTRACE`          | -                                             | NSD uses `gdb` to write call stacks            |

### Read-only root file system

It needs both sides:

- The image has to work without writing to its root file system
- Docker has to enforce it
- Every location which has to be writable is named: `/local` and `/tmp`

It protects the programs and system files of the image. It does not protect what is on writable volumes: the Domino
data, the configuration and any programs or agents stored there can still be changed.

### The tmpfs for /tmp

Docker mounts a tmpfs with `noexec`, `nosuid` and `nodev`, if no other options are given. This was checked on Ubuntu
26.04 with Docker 29.10. Check it on your host:

```bash
docker exec domino grep ' /tmp ' /proc/mounts
```

Without a size the tmpfs can grow to the default of the kernel, half of the memory of the host. A limit such as
`/tmp:size=2g` can be set. It is not tested: check how much your server needs in `/tmp` before you set one.

### Capabilities

`cap_drop` and `cap_add` define which capabilities are possible in the container. They don't give them to every
process. Domino runs as `notes` without capabilities, and only `bindsock` and `gdb` get theirs through their file
capability:

```bash
docker exec domino grep '^Cap' /proc/self/status
```

Expected: `CapEff` is all zero, and `CapBnd` is `0000000000080400`, the two added capabilities. `getcap` lists the file
capabilities: `docker exec domino getcap -r / 2>/dev/null`.

`SYS_PTRACE` is a powerful capability: it allows a process to inspect and change other processes in the container. It
is there for NSD, also for the NSD which Domino runs automatically after a crash. Because `gdb` has the file
capability, Linux does not start `gdb` at all without `SYS_PTRACE` in the container: it fails with
`operation not permitted`. A Domino server running without it was not tested.

### Do not set no-new-privileges

`no-new-privileges` is a common recommendation, but not for Domino. It prevents a program from getting more rights
when it is started, including the rights of a file capability. `bindsock` and `gdb` would not get the capabilities they
need.

### Do not add these

| Option                          | Why not                                                      |
|---------------------------------|--------------------------------------------------------------|
| `--privileged`                  | removes almost all of the isolation                          |
| Mounting `/var/run/docker.sock` | gives the container control over the host                    |
| Mounting host system paths      | `/`, `/etc` and similar let the container change the host    |

### Volumes and bind mounts

The Domino data and the server ID have to be protected on the host, whatever kind of volume is used. A volume is not a
security boundary by itself: access depends on the user and group IDs, the permissions of the files and of the
folders above them, and on who can reach the storage.

With a named volume, as in the examples, Docker manages the data. If you mount a host directory to `/local` instead,
the user with UID 1000 on the host owns the Domino data and the server ID. That is true even without any Docker or
`sudo` rights. Decide who has that UID on the host. A host directory should not be writable for everyone.

For volume types, owner and group IDs, separate volumes for larger servers and SELinux labels see
[Container volumes](https://opensource.hcltechsw.com/domino-container/concept_volumes/) of the Domino container project.

### Checking a running container

Check the running container and not only the compose file.

<!-- {% raw %} -->
```bash
docker inspect domino --format 'ReadOnly={{.HostConfig.ReadonlyRootfs}} Privileged={{.HostConfig.Privileged}}'
docker inspect domino --format 'CapDrop={{.HostConfig.CapDrop}} CapAdd={{.HostConfig.CapAdd}}'
docker inspect domino --format 'SecurityOpt={{.HostConfig.SecurityOpt}}'
docker inspect domino --format 'PidMode={{.HostConfig.PidMode}} NetworkMode={{.HostConfig.NetworkMode}}'
docker inspect domino --format 'User={{.Config.User}}'
docker inspect domino --format '{{range .Mounts}}{{.Source}} -> {{.Destination}}{{println}}{{end}}'
docker exec domino id
docker exec domino touch /test
```
<!-- {% endraw %} -->

Expected:

- a read-only root file system, not privileged
- `ALL` dropped, two capabilities added
- no `seccomp=unconfined` and no `apparmor=unconfined` in `SecurityOpt`
- `PidMode` empty, `NetworkMode` not `host`
- the user is `notes` or UID 1000
- the last command fails with `Read-only file system`. `Permission denied` would not show that the file system is
  read-only

### Not covered here

- Docker daemon settings, user namespace remapping and rootless Docker
- Image updates and vulnerability scans

## Operating the container host securely

**A member of the `docker` group gets permissions which usually only root has, on the host and not only inside
containers.** So no normal user should be in that group.

This section shows how to give an operator the few commands needed for a Domino
container with `sudo`, and what else to look at on the host.

### Accounts and roles

Keep the technical account and the accounts of people apart. The examples use `jdoe` as the personal account of an
operator.

| Account                | Access                                                                              |
|------------------------|-------------------------------------------------------------------------------------|
| `notes`                | owns the Domino data. No `docker` group, no `sudo`, ideally no interactive login    |
| Operator               | personal account: status, logs, start, stop and restart through a `sudo` rule       |
| Domino administrator   | personal account: in addition a shell in the container                              |
| Infrastructure admin   | personal account: full `sudo` with password, runs `docker` and `dominoctl`          |

Personal accounts show in the `sudo` log who did what.

### Set it up

Do the steps in this order, else you can lock yourself out. Run the commands as root, for example after `sudo -i`.

1. Make sure an administrator account with full `sudo` exists, and log in with it once.
2. Check which scripts and jobs run `docker` or `dominoctl` as `notes` or another user you are going to restrict.
3. Create the groups and add the personal accounts. A Domino administrator is a member of both groups:

```bash
# Ubuntu
groupadd domino-operators && groupadd domino-admins
usermod -aG domino-operators jdoe
usermod -aG domino-operators,domino-admins <domino administrator>

# Alpine, needs the sudo package
addgroup domino-operators && addgroup domino-admins
addgroup jdoe domino-operators
addgroup <domino administrator> domino-operators && addgroup <domino administrator> domino-admins
```

4. Check that `sudo` reads the folder `/etc/sudoers.d`. Without the include line a file there is silently ignored,
   and `visudo` does not warn about it:

```bash
sudo grep includedir /etc/sudoers     # expected: @includedir /etc/sudoers.d
```

5. Create the rules with `visudo -f /etc/sudoers.d/domino`:

```
%domino-operators ALL=(root) /usr/bin/docker ps, \
                             /usr/bin/docker logs --tail 200 domino, \
                             /usr/bin/docker start domino, \
                             /usr/bin/docker stop domino, \
                             /usr/bin/docker restart domino

# Optional: a shell in the container for Domino administrators
%domino-admins ALL=(root) /usr/bin/docker exec --user 1000 -it domino /bin/bash
```

Check the path of Docker on your host with `command -v docker`.

6. Remove `notes` and every other normal user from the `docker` group, and remove other `sudo` rules they have:

```bash
gpasswd -d notes docker      # Ubuntu
delgroup notes docker        # Alpine
```

A group change applies to new logins only. End the running sessions of the user, including `tmux` and `screen`, and
restart services and background processes which run under that account.

### Check it

```bash
id notes                     # no "docker" in the list
sudo -l -U jdoe              # as administrator: only the commands of the rule
```

Then log in as the operator. These work:

```bash
sudo docker ps
sudo docker restart domino
```

These have to be refused:

```bash
docker ps
sudo docker exec --user 1000 -it domino /bin/bash     # allowed for domino-admins only
sudo docker exec -u 0 -it domino /bin/bash
sudo docker run --rm hello-world
```

The rules were tested on Ubuntu 26.04 with `sudo-rs` 0.2.13: the listed commands work, the shell works for
`domino-admins` only, and variations of the commands are refused. For the test the rules had `NOPASSWD`, so the password
prompt was not part of it. They were not tested on Alpine or with the traditional `sudo`.

### Keep it tight

- **No wildcards** in the rules.
- **Never allow a general `docker`, `docker run`, `docker cp` or `docker compose`.** That is full root again.
- **Operators must not be able to change** anything which an administrator or an automated job uses with full rights:
  compose files, `.env` files, build directories, scripts and other configuration.
- **The container has to be hardened,** see [Running containers securely](#running-containers-securely).
  The shell of the rule runs with UID 1000, not as root.
- **A shell in the container is still powerful.** It gives access to the Domino data, `notes.ini` and the ID files.
  Give it only to people who are allowed to administer the server.

### Do not allow dominoctl through sudo

`dominoctl` loads its configuration from a `.dominoctl` directory in the current directory or in the home directory,
and runs that file as a shell script. A user who is allowed to run `dominoctl` with `sudo` can put any command into
such a file and becomes root.

The setting `CONTAINER_SCRIPT_USE_SUDO=yes` is no way around this. The script then runs many different `docker`
commands with `sudo`, which only works if the user may run `docker` without restriction.

Administrators run `dominoctl` with full rights. Operators use the commands of the rule.

### The rest of the host

The `docker` group is not the only way to control Docker.

| Topic            | What to do                                                                               |
|------------------|------------------------------------------------------------------------------------------|
| Docker socket    | keep `/var/run/docker.sock` at `root:docker`, mode `660`, and don't mount it into containers |
| Docker API       | don't offer it on the network, see below                                                 |
| Updates          | patch the host kernel and Docker                                                         |
| Published ports  | Docker adds its own firewall rules. Rules of tools like `ufw` may not apply to them      |

Do not expose the Docker API over the network unless you explicitly need it. Where remote access is necessary, require
mutual TLS, restrict the network access and control the client keys carefully. TLS verifies who connects, it does not
limit what that client can do: a Docker client certificate is in effect a root password for the host.

To check a host:

```bash
getent group docker
getent passwd | awk -F: -v gid="$(getent group docker | cut -d: -f3)" '$4 == gid {print $1}'   # primary group
ls -l /var/run/docker.sock       # a "+" after the permissions means there are additional ACLs
sudo ss -ltnp | grep dockerd     # no output: the Docker API does not listen on the network
sudo cat /etc/docker/daemon.json # if it exists: look for "hosts"
```

A process keeps its groups until it ends, also after the user was removed from a group. Restart the host if you are
not sure. Look for other Docker daemons and sockets too, for example of a rootless installation.

Don't rely on a host security scanner to report the members of the `docker` group. Check it yourself.
