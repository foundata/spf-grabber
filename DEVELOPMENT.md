# Developing spf-grabber

<!--
SPDX-FileCopyrightText: foundata GmbH <https://foundata.com>
SPDX-License-Identifier: GPL-3.0-or-later
-->

This document is for people who change spf-grabber or release it. Using it is
described in the [README](./README.md).


## Table of contents<a id="table-of-contents"></a>

- [Prerequisites](#prerequisites)
- [Project structure](#project-structure)
- [Development standards](#development-standards)
- [Checks](#checks)
  - [Tests](#tests)
- [Releases](#releases)
  - [If something goes wrong](#releases-recovery)


## Prerequisites<a id="prerequisites"></a>

- Bash 4.4 or newer and GNU coreutils, as for running spf-grabber. The tests
  need no `dig` and no network. One test uses `python3` to create a socket and
  is skipped without it.
- [shfmt](https://github.com/mvdan/sh) and
  [ShellCheck](https://www.shellcheck.net/) for the shell scripts.
- [rumdl](https://github.com/rvben/rumdl) for the Markdown files.
- [`reuse`](https://reuse.software/) for the licensing information.
- For releases only: [`releasing`](https://github.com/foundata/releasing) 7.2 or
  newer below 8, an authenticated [`gh`](https://cli.github.com/) and push
  access to the repository. Install `releasing` with
  [uv](https://docs.astral.sh/uv/):

  ```sh
  uv tool install 'releasing>=7.2,<8'
  ```


## Project structure<a id="project-structure"></a>

- `spf-grabber.sh`: the program. It is installed as `spf-grabber`.
- `tests/run.sh`: the test runner. It sources every file in `tests/cases/` in
  name order.
- `tests/fake-dig`: answers queries from zone fixtures in place of `dig`.
  spf-grabber runs it through `SPF_GRABBER_DIG`.
- `tests/fixtures/`: captured `dig` output that the fake replays.
- `.releasing.toml`: the release declaration that the `release` command reads.


## Development standards<a id="development-standards"></a>

Changes follow the foundata guides for
[shell scripts](https://foundata.com/en/guidelines/shell-scripting/),
[Markdown](https://foundata.com/en/guidelines/markdown/) and
[commit messages](https://foundata.com/en/guidelines/git-commits/). A change
that users notice gets an entry under `Unreleased` in
[`CHANGELOG.md`](./CHANGELOG.md), in the same commit.

spf-grabber stays one Bash script, although the shell guide suggests another
language for logic of this size: it is one file that needs only Bash, coreutils
and `dig`, with no runtime to install. It needs Bash rather than POSIX `sh` for
arrays, associative arrays, extended globs and case conversion. It carries the
guide's
[boilerplate](https://foundata.com/en/guidelines/shell-scripting/#shell-boilerplate)
in full, between the version markers; update that block only as the guide
describes, in a commit of its own.


## Checks<a id="checks"></a>

Run these from the repository root before every commit. Each one must exit with
status 0:

```bash
bash tests/run.sh

files=(spf-grabber.sh tests/run.sh tests/fake-dig tests/cases/*.sh)
bash -O extglob -n spf-grabber.sh
shfmt --language-dialect bash --indent 2 --case-indent --binary-next-line --simplify --diff "${files[@]}"
shellcheck --shell=bash --severity=style --exclude=SC2292 --enable=all "${files[@]}"

rumdl check --config .rumdl.toml --deny-config-warnings .
reuse lint
```

The `files` array needs Bash. To apply the formatting instead of showing it,
replace `--diff` with `--write` in the `shfmt` line, and run `rumdl fmt` with
the same options as `rumdl check`.


### Tests<a id="tests"></a>

The tests need Bash and GNU coreutils and no network: `tests/fake-dig` answers
from zone fixtures in place of `dig`, with dig's output format and exit
statuses. Run them as a regular user, not as root:

```sh
bash tests/run.sh
```

The runner prints one line per test and a summary, and exits with status 1 if a
test failed. It runs the script through a link named `spf-grabber`, the name it
is installed under, which its messages carry. It keeps its temporary files below
`TMPDIR`, by default `/var/tmp`, and removes them at the end, also when a
signal stops it. Each file in `tests/cases/` holds the cases of one area; the
runner sources them in name order.


## Releases<a id="releases"></a>

A release of spf-grabber consists of:

- one [Semantic Versioning](https://semver.org/spec/v2.0.0.html) `X.Y.Z`
  version, stated in `CHANGELOG.md` and in the `VERSION` constant of
  `spf-grabber.sh`, which `--version` prints
- one annotated `vX.Y.Z` Git tag
- one GitHub release for that tag, with the changelog section as its notes.

Nothing is built or uploaded. Users download `spf-grabber.sh` at the tag of the
latest GitHub release, as the
[installation instructions](./README.md#installation) show.

`release` checks that the version, the changelog and the tag agree. It does not
test spf-grabber; the [checks](#checks) do. The tag names the commit those
checks ran on, so run them again after any further commit. `--dry-run` does not
make every command offline: some still ask the remote or GitHub.

The commands below share one shell session. After an interruption, set `version`
again before you continue.

1. **Decide the version.** Follow Semantic Versioning against what users depend
   on: the command name, the options, the output on standard output, the exit
   statuses, `SPF_GRABBER_DIG` and `NO_COLOR`.

   ```sh
   version="<CHANGEME version>" # major.minor.patch
   ```

2. **Move the version and the changelog to the release.**

   ```sh
   release version bump "${version}"
   release changelog release "${version}"

   release version check --expect "${version}"
   release changelog check
   ```

   `version bump` rewrites the `VERSION` constant in `spf-grabber.sh`.
   `changelog release` turns the entries under `Unreleased` into a dated section
   and updates the links at the end of `CHANGELOG.md`. The tests read the
   expected version from the script, so they need no change.

3. **Run the checks, review and commit.** The tag will name this commit.

   ```sh
   bash tests/run.sh
   git diff
   git add -- spf-grabber.sh CHANGELOG.md
   git commit -m "release: prepare ${version}"
   git status --short
   ```

   Run the remaining [checks](#checks) as well if anything else changed since
   they last passed.

4. **Tag the commit and publish the branch and the tag.**

   ```sh
   release tag create "${version}"
   release push "${version}"
   ```

   `release push` pushes the branch first and the tag second, and refuses when
   the branch does not contain the tag.

5. **Create the GitHub release.** Its notes are the changelog section of the
   version.

   ```sh
   release forge release-create "${version}"
   ```

6. **Verify the release.** `verify` checks that the remote holds the tag and
   that GitHub reports the release as the latest one. `status` shows which steps
   are done; it also helps at any point in between.

   ```sh
   release verify --version "${version}"
   release status "${version}"
   ```


### If something goes wrong<a id="releases-recovery"></a>

Before the tag is pushed, fix the problem, amend the release commit or add a
commit, and continue from step 3.

After the tag is pushed and before the GitHub release exists, delete the tag
locally and on the remote, then continue from step 3:

```sh
release tag delete "${version}"
```

Once the GitHub release exists, the version is spent: users may already have
downloaded it. Fix the problem in a new patch version.
