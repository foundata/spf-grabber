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

### Added

- `--domains-file` reads domains from a file or standard input.
- `--output` writes the list to a file atomically and removes its temporary
  file when the run ends, also on `SIGHUP`, `SIGINT` and `SIGTERM`. A new list
  keeps the mode, the ACLs and, where allowed, the owner and group of an
  existing file; `--mode` sets the mode, also of an existing or unchanged file.
- `--cidr` prints a prefix length for single addresses too.
- Warnings when a policy exceeds the RFC 7208 processing limits; `--strict`
  turns them into failures.
- `--keep-going` skips domains whose policy fails and then exits with status 3.
- A warning when the list may be broader than the policy.
- `--resolver`, `--timeout` and `--tries` for the DNS queries.
- `-4` and `-6` print one address family only.
- Expansion of the `%{d}` macro in domain names, with transformers and
  delimiters.
- `SPF_GRABBER_DIG` names the `dig` executable to run.
- `--collapse` drops networks that another listed network covers.
- Messages are colored on a terminal; `NO_COLOR`, `TERM=dumb` or an unset
  `TERM` turns that off.

### Changed

- Networks are validated and normalized, single addresses are printed without a
  prefix length, and IPv4 networks come before IPv6 networks.
- `+all`, networks shorter than `--min-prefix4` or `--min-prefix6` and lists
  with fewer than `--min-entries` entries fail the run.
- Networks outside global unicast space, including the documentation and
  benchmarking ranges, are dropped unless `--allow-non-global` is given.
- Improved documentation.
- Lists that cover more addresses than `--max-total4` or `--max-total6` allow
  fail the run.
- The script is `spf-grabber.sh` in the repository; it is still installed as
  `spf-grabber`.
- Messages start with the name the command was run under, so `spf-grabber.sh`
  when run from the repository.

### Fixed

- A DNS timeout or `SERVFAIL` no longer shrinks the list: the run writes nothing
  and exits with status 4.
- An answer without recursion counts as a temporary DNS failure instead of an
  empty answer.
- At most 100 MX names are resolved per domain.
- Warnings and `--verbose` lines no longer fail the run when standard error is
  full or closed.


## [1.0.0] - 2021-09-30

### Added

- All functionality and files.


[unreleased]: https://github.com/foundata/spf-grabber/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/foundata/spf-grabber/releases/tag/v1.0.0
