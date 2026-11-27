# Changelog

<!--
SPDX-FileCopyrightText: foundata GmbH <https://foundata.com>
SPDX-License-Identifier: GPL-3.0-or-later
-->

Notable, user-facing changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project adheres to
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).


## [Unreleased]

- Nothing worth mentioning right now.


## [2.1.0] - 2026-11-27

### Added

- Expansion of the `%{o}` macro, the sender's domain, as the domain given on
  the command line.
- Expansion of the `%{v}` macro: a term with it is evaluated once for IPv4
  senders, with `in-addr`, and once for IPv6 senders, with `ip6`, and each
  result and its lookups count for that family only.

### Changed

- Exclusions are taken out of the list: a mechanism with `-`, `~` or `?` is
  looked up like any other, and the later mechanisms of its record add only
  what it does not match, because the first match decides. A network that holds
  an excluded one is split into the networks outside it. The warning that the
  list may be broader than the policy remains for exclusions whose senders
  cannot be listed, and a new warning says when an exclusion may take out too
  much. The target of an include that does not pass only excludes, without the
  prefix length guard and the non-global filter. With these lookups, their void
  lookups count, a temporary DNS failure ends the run with exit status 4, and a
  `-include` of a domain without an SPF record fails the domain, as an
  `include` does. More than 10000 networks in the list of one domain always
  fail it.
- An `exists` whose name needs no concrete sender is looked up instead of
  skipped with a warning. Without an A record it matches no sender. With one it
  matches every sender: it fails the domain as `+all` does, or ends the record
  as `-all` does when its qualifier is `-`, `~` or `?`.
- `-4` and `-6` evaluate the policies for that address family only, instead of
  filtering the output: the address lookups, the networks and the limits of the
  other family are left out, so a failure that concerns only the other family
  no longer fails the run.
- `--strict` also fails a domain whose policy authorizes senders that cannot be
  listed: a passing `ptr`, or a passing term with a macro that needs a concrete
  sender, such as `%{i}`. Without `--strict` they still warn.
- The warnings about the DNS, void lookup and MX name limits name the address
  family, such as "for IPv6 senders", when only one family exceeds the limit.

### Fixed

- With `--output`, the temporary file is created for the write and removed
  again right after the check before the DNS queries, so a `SIGKILL` during the
  queries no longer leaves it next to the output file.


## [2.0.0] - 2026-11-27

### Added

- `--domains-file` reads domains from a file or standard input.
- `--output` writes the list to a file atomically and removes its temporary
  file when the run ends, also on `SIGHUP`, `SIGINT` and `SIGTERM`. A new list
  keeps the mode, the ACLs and, where allowed, the owner and group of an
  existing file; `--mode` sets the mode, also of an existing or unchanged file.
- `--cidr` prints a prefix length for single addresses too.
- Warnings when a policy exceeds the RFC 7208 processing limits; `--strict`
  turns them into failures.
- `--keep-going` skips domains whose policy fails permanently and then exits
  with status 3.
- A warning when the list may be broader than the policy.
- `--resolver`, `--timeout` and `--tries` for the DNS queries.
- `-4` and `-6` print one address family only.
- Expansion of the `%{d}` macro in domain names, with transformers and
  delimiters.
- `SPF_GRABBER_DIG` names the `dig` executable to run.
- `--collapse` drops networks that another listed network covers.
- Short options can be bundled, such as `-qk`; options with a value accept
  `-o FILE`, `-oFILE`, `--output FILE` and `--output=FILE`.
- Messages are colored on a terminal; `NO_COLOR`, `TERM=dumb` or an unset
  `TERM` turns that off.

### Changed

- Networks are validated and normalized: host bits are cleared, single
  addresses are printed without `/32` or `/128`, IPv4 networks come before IPv6
  networks, and each family is sorted numerically instead of as text.
- `all` and `+all`, networks shorter than `--min-prefix4` or `--min-prefix6` and
  lists with fewer than `--min-entries` entries fail the run. The default of
  `--min-entries` is 1, so an empty list fails too.
- Networks outside global unicast space, including the documentation and
  benchmarking ranges, are dropped unless `--allow-non-global` is given.
- Lists that cover more addresses than `--max-total4` or `--max-total6` allow
  fail the run.
- A domain whose policy needs more than 100 DNS lookups or more than 100 MX
  names fails, also without `--strict`. An include that is reached twice counts
  twice.
- A term with invalid macro syntax, with an expansion that is no host name, or
  with `%{c}`, `%{r}` or `%{t}`, which only explanations may use, is a syntax
  error and fails the domain. Version 1.0.0 warned and skipped such terms.
- The script is `spf-grabber.sh` in the repository; it is still installed as
  `spf-grabber`.
- Messages start with the name the command was run under, so `spf-grabber.sh`
  when run from the repository.
- Improved documentation.

### Fixed

- A DNS timeout or `SERVFAIL` no longer shrinks the list: the run writes nothing
  and exits with status 4.
- An answer without recursion counts as a temporary DNS failure instead of an
  empty answer.
- Warnings and `--verbose` lines no longer fail the run when standard error is
  full or closed.


## [1.0.0] - 2021-09-30

### Added

- All functionality and files.


[unreleased]: https://github.com/foundata/spf-grabber/compare/v2.1.0...HEAD
[2.1.0]: https://github.com/foundata/spf-grabber/releases/tag/v2.1.0
[2.0.0]: https://github.com/foundata/spf-grabber/releases/tag/v2.0.0
[1.0.0]: https://github.com/foundata/spf-grabber/releases/tag/v1.0.0
