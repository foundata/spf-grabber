# spf-grabber

<!--
SPDX-FileCopyrightText: foundata GmbH <https://foundata.com>
SPDX-License-Identifier: GPL-3.0-or-later
-->

Collect the IPv4 and IPv6 networks that the SPF records of mail domains
authorize, as a validated list for firewall aliases and allowlists.


## Table of contents<a id="table-of-contents"></a>

- [Overview](#overview)
- [Requirements](#requirements)
- [Installation](#installation)
- [Usage](#usage)
- [Running the tests](#tests)
- [Licensing, copyright](#licensing-copyright)
  - [Trademarks](#trademarks)
- [Author information](#author-information)


## Overview<a id="overview"></a>

`spf-grabber` resolves the SPF policies (RFC 7208) of one or more mail domains
and prints the IPv4 and IPv6 networks that those policies authorize to send
mail. The list is validated, normalized, deduplicated and sorted, one network
per line, so that other software can load it without parsing SPF itself. Typical
consumers are a firewall alias that limits who may connect to port 25, for
example a URL table alias in pfSense or OPNsense, and the allowlists of mail
software.

The tool is a single Bash script. It follows `include` and `redirect`, resolves
`a` and `mx` to addresses and joins TXT records that DNS splits into several
strings. It checks every address and prefix length and clears host bits.
Mechanisms with the qualifier `-`, `~` or `?` are skipped, and `exists` and
`ptr` add nothing, because their result depends on the sender of a particular
connection. The macro `%{d}` is expanded; a name that holds another macro adds
nothing. When a skipped mechanism comes before one that adds networks,
`spf-grabber` warns that the list may be broader than the policy.

Only a complete list is written: a permanent failure of a policy, a guard
violation or a temporary DNS failure leaves the existing output file as it is
and ends with a non-zero exit status.


## Requirements<a id="requirements"></a>

- Bash 4.4 or newer. The script checks the version when it starts.
- `dig` from BIND 9. The environment variable `SPF_GRABBER_DIG` names another
  executable.
- GNU coreutils: `sort`, `mktemp`, `mv`, `chmod`, `rm` and `cat`. `--output`
  uses `mv -T` and `chmod --reference`, which are GNU options.
- A DNS resolver.


## Installation<a id="installation"></a>

`spf-grabber` is one file. Install `dig` with the package `bind9-dnsutils` on
Debian and Ubuntu or `bind-utils` on Fedora, RHEL and derivatives, then copy the
script into `PATH`:

```sh
sudo apt-get install bind9-dnsutils # Debian, Ubuntu
sudo dnf install bind-utils         # Fedora, RHEL and derivatives
sudo install -m 0755 spf-grabber /usr/local/bin/spf-grabber
```


## Usage<a id="usage"></a>

```text
spf-grabber [OPTION]... [DOMAIN]...
```

Give the domains as arguments, in files, or both. At least one domain is
required. Domains are lower-cased, one trailing dot is removed and duplicates
are evaluated once. A domain must be an ASCII host name; pass internationalized
names in A-label form (`xn--`). `spf-grabber --help` lists all options.

`--domains-file FILE` reads more domains from a file, one per line. Blank lines
and text after `#` are ignored, and `-` reads standard input.

`--output FILE` writes the list to a file instead of standard output. The list
goes to a temporary file in the directory of FILE, which is then renamed over
FILE, so a reader sees the old or the new list, never a partial one. An
unchanged list leaves the file untouched. `--mode` sets the permission bits of a
new file. A firewall such as pfSense or OPNsense can load such a file from a web
server into a URL table alias:

```sh
spf-grabber --output /var/www/spf/allowlist.txt example.com example.net
```

The list holds IPv4 before IPv6 networks, each family sorted numerically, with
IPv6 networks printed per RFC 5952. Single addresses are printed without a
prefix length unless `--cidr` is given. `-4` and `-6` print one address family
only. `--collapse` drops networks that another listed network covers completely.

`all` and `+all` fail the domain, because such a policy authorizes every
address. A network shorter than `--min-prefix4` (default 8) or `--min-prefix6`
(default 16) fails it as well, and a list with fewer than `--min-entries`
entries (default 1) is not written. Networks outside global unicast space, such
as `10.0.0.0/8` or `fe80::/10`, are dropped with a warning unless
`--allow-non-global` is given.

RFC 7208 section 4.6.4 limits a policy to 10 terms that cause DNS lookups and to
2 void lookups. A violation is a warning by default and fails the domain with
`--strict`. `--keep-going` skips domains whose policy fails permanently instead
of failing the whole run.

`--resolver` queries the given DNS server instead of the system resolver;
`--timeout` and `--tries` set the time and the attempts per query.

The exit status is 0 on success, 1 when a domain's policy failed permanently or
the result violates a guard, 2 for a usage error, 3 when `--keep-going` skipped
at least one domain and 4 when a DNS query failed temporarily. `SIGHUP`,
`SIGINT` and `SIGTERM` end a run with 129, 130 and 143; nothing is written.


## Running the tests<a id="tests"></a>

The tests need Bash and GNU coreutils and no network: `tests/fake-dig` answers
from zone fixtures in place of `dig`. Run them as a regular user, not as root:

```sh
bash tests/run.sh
```

The runner prints one line per test and a summary, and exits with status 1 if a
test failed. It keeps its temporary files below `TMPDIR`, by default `/var/tmp`,
and removes them at the end.


## Licensing, copyright<a id="licensing-copyright"></a>

<!--REUSE-IgnoreStart-->
<!-- should match SPDX-PackageSupplier -->
Copyright (c) 2021, foundata GmbH <https://foundata.com>

This project is licensed under the GNU General Public License v3.0 or later
(SPDX-License-Identifier: `GPL-3.0-or-later`), see
[`LICENSES/GPL-3.0-or-later.txt`](./LICENSES/GPL-3.0-or-later.txt)
for the full text.

The [`REUSE.toml`](./REUSE.toml) file provides detailed licensing and copyright
information in a human- and machine-readable format. This includes parts that
may be subject to different licensing or usage terms, such as third-party
components. The repository conforms to the
[REUSE specification](https://reuse.software/spec/). You can use
[`reuse spdx`](https://reuse.readthedocs.io/en/latest/readme.html#cli) to create
an
[SPDX software bill of materials (SBOM)](https://en.wikipedia.org/wiki/Software_Package_Data_Exchange).
<!--REUSE-IgnoreEnd-->


### Trademarks<a id="trademarks"></a>

Own and licensed trademarks used in this repository:

- foundata® is a trademark of [IPAM GmbH](https://ipam-services.com/),
  registered in Germany, the European Union, licensed to
  [foundata GmbH](https://foundata.com/).


## Author information<a id="author-information"></a>

This [project](https://foundata.com/en/projects/) was created and is maintained
by [foundata](https://foundata.com/).
