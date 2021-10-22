# spf-grabber

Collect the IPv4 and IPv6 networks that the SPF records of mail domains authorize, as a list for firewall aliases and allowlists.


## Table of contents<a id="table-of-contents"></a>

- [Overview](#overview)
- [Requirements](#requirements)
- [Installation](#installation)
- [Usage](#usage)
- [Licensing, copyright](#licensing-copyright)
- [Author information](#author-information)


## Overview<a id="overview"></a>

`spf-grabber` resolves the SPF policies (RFC 7208) of one or more mail domains and prints the IPv4 and IPv6 networks that those policies authorize to send mail. The list is deduplicated and sorted, one network per line, so that other software can load it without parsing SPF itself. Typical consumers are a firewall alias that limits who may connect to port 25, for example a URL table alias in pfSense or OPNsense, and the allowlists of mail software.

The tool is a single Bash script. It follows `include` and `redirect`, resolves `a` and `mx` to addresses and joins TXT records that DNS splits into several strings. Mechanisms with the qualifier `-`, `~` or `?` are skipped, and `exists` and `ptr` add nothing, because their result depends on the sender of a particular connection. A name that holds a macro adds nothing either.


## Requirements<a id="requirements"></a>

- Bash 4.4 or newer. The script checks the version when it starts.
- `dig` from BIND 9.
- `sort` and `cat`.
- A DNS resolver.


## Installation<a id="installation"></a>

`spf-grabber` is one file. Install `dig` with the package `bind9-dnsutils` on Debian and Ubuntu or `bind-utils` on Fedora, RHEL and derivatives, then copy the script into `PATH`:

```sh
sudo apt-get install bind9-dnsutils # Debian, Ubuntu
sudo dnf install bind-utils         # Fedora, RHEL and derivatives
sudo install -m 0755 spf-grabber /usr/local/bin/spf-grabber
```


## Usage<a id="usage"></a>

```text
spf-grabber [OPTION]... [DOMAIN]...
```

Give the domains as arguments, in files, or both. At least one domain is required. Domains are lower-cased, one trailing dot is removed and duplicates are evaluated once. A domain must be an ASCII host name; pass internationalized names in A-label form (`xn--`). `spf-grabber --help` lists all options.

`--domains-file FILE` reads more domains from a file, one per line. Blank lines and text after `#` are ignored, and `-` reads standard input.

The exit status is 0 on success, 1 when a domain's policy failed permanently and 2 for a usage error.


## Licensing, copyright<a id="licensing-copyright"></a>

Copyright (c) 2021, foundata GmbH <https://foundata.com>

This project is licensed under the [GNU General Public License v3.0](https://www.gnu.org/licenses/gpl-3.0.html) or later. See [`LICENSE`](./LICENSE) for the full text.


## Author information<a id="author-information"></a>

This [project](https://foundata.com/en/projects/) was created and is maintained by [foundata](https://foundata.com/).
