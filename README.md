# spf-grabber

<!--
SPDX-FileCopyrightText: foundata GmbH <https://foundata.com>
SPDX-License-Identifier: GPL-3.0-or-later
-->

Collect the IPv4 and IPv6 networks that the SPF records of mail domains
authorize, as a validated list for firewall aliases and allowlists.


## Table of contents<a id="table-of-contents"></a>

- [Overview](#overview)
- [How spf-grabber reads SPF policies](#how-it-reads-spf)
  - [Terms](#terms)
  - [Limits](#limits)
  - [What cannot be listed](#not-listable)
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
`a` and `mx` to addresses, joins TXT records that DNS splits into several
strings, checks every address and prefix length, and clears host bits. Only a
complete list is written: a permanent failure of a policy, a guard violation or
a temporary DNS failure leaves the existing output file as it is and ends with a
non-zero exit status.


## How spf-grabber reads SPF policies<a id="how-it-reads-spf"></a>

For each domain, `spf-grabber` queries the TXT records, joins the
character-strings of each record and selects the record that starts with
`v=spf1`. A domain without such a record, or with more than one, fails. The same
applies to every domain reached through `include` or `redirect`. It then
collects every network for which an SPF check could answer `pass`.


### Terms<a id="terms"></a>

Mechanisms with the qualifier `+` or without a qualifier add networks. A
mechanism with `-`, `~` or `?` is skipped without a DNS query. Such an exclusion
cannot be expressed in a flat list, so when it comes before a mechanism that
adds networks, `spf-grabber` warns once per domain that the list may be broader
than the policy.

|                    Term                    | What spf-grabber does |
| ------------------------------------------ | --------------------- |
| `ip4:ADDR[/LEN]`, `ip6:ADDR[/LEN]`         | Checks the network and adds it. |
| `a[:NAME][/LEN4][//LEN6]`                  | Looks up the A and AAAA records of NAME, by default of the domain whose record is read, and adds each address with the given prefix lengths. |
| `mx[:NAME][/LEN4][//LEN6]`                 | Looks up the MX records of NAME, then the A and AAAA records of every mail exchanger, and adds them as for `a`. A null MX (`0 .`) adds nothing. |
| `include:NAME`                             | Reads the policy of NAME and adds its networks. |
| `redirect=NAME`                            | Reads the policy of NAME in place of the current one, after all mechanisms, when the record has no `all`. |
| `-all`, `~all`, `?all`                     | Ends the record. Later terms and `redirect` are not read. |
| `all`, `+all`                              | Fails the domain: the policy authorizes every address. |
| `exists:NAME`, `ptr[:NAME]`                | Warns and adds nothing. |
| `exp=...` and other `name=value` modifiers | Ignored.              |
| Anything else                              | Fails the domain with a syntax error that quotes the term. |

The macros `%{d}` (the domain whose record is read), `%%`, `%_` and `%-` are
expanded. A name that holds any other macro, such as `%{i}` or `%{s}`, depends
on a concrete sender: `spf-grabber` warns and adds nothing for that term. A name
that does not expand to a valid host name, an invalid address or prefix length,
or an empty name after a colon is a syntax error. Every term of a record is
checked before the first one is evaluated, so a syntax error after `-all` also
fails the domain.


### Limits<a id="limits"></a>

RFC 7208 section 4.6.4 limits a policy to 10 terms that cause DNS lookups
(`include`, `a`, `mx`, `ptr`, `exists` and `redirect`), to 2 void lookups (an
answer with NXDOMAIN or without a record of the requested type), and to 10 MX
names per `mx`. `spf-grabber` counts them per domain given on the command line,
across all includes and redirects. A term counts even when it is skipped for its
qualifier or for a macro. A domain that is included twice is evaluated once and
counted twice. Void lookups of `a` count separately for IPv4 and IPv6, because
an SPF check queries only the family of the connecting address.

A violation is a warning by default, because SPF checkers differ and mail from
such senders often still arrives. With `--strict` it fails the domain.
Independent of `--strict`, more than 100 lookups for one domain, a recursion
deeper than 20 levels and an include or redirect loop always fail the domain.


### What cannot be listed<a id="not-listable"></a>

The result of `exists`, of `ptr` and of a macro such as `%{i}` depends on the
address or the sender of a particular connection. No finite list can represent
them, so their senders are missing from the list. Exclusions with `-`, `~` or
`?` cannot be represented either; the list then holds addresses that the policy
rejects.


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
