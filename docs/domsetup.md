---
layout: default
title: Domino Setup Client
nav_order: 12
description: "Remote Domino server setup with domsetup"
has_children: false
---

# Domino Setup Client (domsetup)

`domsetup.sh` configures a new Domino server remotely. It posts a One-Touch Setup (OTS) JSON file, and optionally a
`server.id`, to the setup listener of a Domino container which is waiting for its configuration.

The listener is part of the [HCL Domino Container Community image](https://opensource.hcltechsw.com/domino-container/)
and is enabled with `DOMSETUP_ENABLED=1`. See
[run_domsetup.md](https://github.com/HCL-TECH-SOFTWARE/domino-container/blob/main/docs/run_domsetup.md) for the server side.

## Requirements

`bash`, `curl`, `openssl` and `jq`

The `install_dominoctl` script also installs the client as `domsetup` command.

## Usage

First server:

```
domsetup ots.json
```

Additional server with its `server.id`:

```
domsetup ots.json server.id
```

The host name is read from the OTS JSON file and the default port is `1352`.

| Option               | Description                                                          |
|----------------------|----------------------------------------------------------------------|
| `-port=<number>`     | Port of the setup listener, if published on another port             |
| `-ip=<address>`      | IP address or DNS name to connect to                                 |
| `-allow_untrusted`   | Accept the self-signed certificate of the listener                   |
| `-token=<value>`     | Verify the server and authenticate the client (`DOMSETUP_TOKEN`)     |
| `-promptempty`       | Prompt for missing parameters, such as the password                  |

`domsetup -help` shows all options and environment variables.
