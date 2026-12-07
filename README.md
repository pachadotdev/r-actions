# CRAN-like package checks

## GitHub Actions Check

One reusable GitHub Actions workflow: install declared dependencies with base
R, run `R CMD build --no-manual`, then `R CMD check --as-cran --no-manual` on
the source tarball. No pak, rcmdcheck, roxygen, or testthat helpers.

This is Linux CRAN-like testing, not a replacement for CRAN submission or
macOS/Windows checks.

Add this to your package's `.github/workflows/check-cran.yaml` (see `.github/ractionsdemo.yaml`):

```yaml
name: CRAN checks

on:
  push:
    branches: [main]
  pull_request:
  workflow_dispatch:
    inputs:
      extra:
        description: Run the extra checks too
        type: boolean
        default: false

permissions:
  contents: read

jobs:
  check-cran:
    uses: pachadotdev/r-actions/.github/workflows/check-cran.yaml@main

  check-cran-extra:
    if: github.event_name == 'workflow_dispatch' && inputs.extra
    uses: pachadotdev/r-actions/.github/workflows/check-cran.yaml@main
    with:
      extra: true
```

## Local Check

The executable `check.sh` runs the same checks in Docker containers. From the
repository root, run the standard four-image matrix:

```sh
./check.sh
```

Run all extra images, or select individual images:

```sh
./check.sh --extra
./check.sh ubuntu-clang gcc16
```

Docker must be installed and able to pull images from
`ghcr.io/r-hub/containers`. By default, the script checks `ractionsdemo/` and
saves each image's dependency, build, and check logs in
`check-results/<image>/`. Temporary source tarballs and check directories are
removed after each run, including failed runs; installation output is saved as
`install.log` on failure when available. Set `PACKAGE_DIR` to check a different
package directory, or `CHECK_RESULTS_DIR` to change the output location.

## Details

Each image runs independently. The workflow honors the image's check flags
and environment, including Valgrind and `donttest`. `rchk` runs its static
analyser instead of `R CMD check`. `nosuggests` installs only hard dependencies
and skips vignettes; other ordinary checks install suggested dependencies too.
Errors and warnings fail the job; notes remain in the logs. Tarballs and
results are uploaded even on failure.

For a package in a subdirectory, use `working-directory: path/to/package`.

For package-specific system libraries, repositories, or preparation, use
`setup` (Bash, inside each Linux container), for example:

```yaml
with:
  setup: |
    echo 'CAPYBARA_FULL_TESTING=yes' >> "$GITHUB_ENV"
    apt-get update
    apt-get install -y libxml2-dev
```

Documentation must already be generated. PDF manuals are skipped, and  vignettes
are built unless the selected check intentionally omits them.
Install any extra vignette tools or non-CRAN dependencies in `setup`.

## Images

Images use `ghcr.io/r-hub/containers/<image>:latest`. See the
[R-hub container list](https://r-hub.github.io/containers/) for all containers.

`check-cran` mirrors the four images in
[cpp4r](https://github.com/pachadotdev/cpp4r/blob/main/Makefile)'s `make check-cran`,
and `extra: true` mirrors `make check-cran-extra`, except that deprecated
images are replaced by their current equivalents (`ubuntu-gcc16`, `clang23`).

| Image | Job | Description | OS |
| --- | --- | --- | --- |
| `ubuntu-clang` | `check-cran` | r-devel-linux-x86_64-debian-clang | Ubuntu 26.04 |
| `ubuntu-gcc16` | `check-cran` | r-devel-linux-x86_64-debian-gcc | Ubuntu 26.04 |
| `ubuntu-next` | `check-cran` | r-patched-linux-x86_64 | Ubuntu 26.04 |
| `ubuntu-release` | `check-cran` | r-release-linux-x86_64 | Ubuntu 26.04 |
| `atlas` | `extra` | Alternative BLAS/LAPACK | Fedora 44 |
| `clang-asan` | `extra` | AddressSanitizer | Ubuntu 26.04, libc++ |
| `clang-ubsan` | `extra` | Undefined Behavior Sanitizer | Ubuntu 26.04, libc++ |
| `clang23` | `extra` | LLVM 23.x | Ubuntu 26.04, libc++ |
| `donttest` | `extra` | Includes `\donttest` examples | Ubuntu 26.04 |
| `gcc16` | `extra` | GCC trunk (16.0) | Fedora 44 |
| `gcc-asan` | `extra` | AddressSanitizer | Fedora 44 |
| `lto` | `extra` | Link-time optimization type mismatches | Ubuntu 26.04 |
| `mkl` | `extra` | Alternative BLAS/LAPACK | Fedora 44 |
| `nold` | `extra` | Without long double | Ubuntu 26.04 |
| `nosuggests` | `extra` | Without suggested packages | Fedora 44 |
| `rchk` | `extra` | Static analysis of native code | Ubuntu 26.04 |
| `valgrind` | `extra` | Memory errors with valgrind | Fedora 44 |

## Deprecated images

Upstream no longer updates these, and the workflow does not use any of them.

| Image | Description | OS | Replacement |
| --- | --- | --- | --- |
| `ubuntu-gcc15` | ex r-devel-linux-x86_64-debian-gcc | Ubuntu 24.04 | `ubuntu-gcc16` |
| `clang21` | LLVM 21.x | Ubuntu 22.04, libc++ | `clang23` |
| `clang22` | LLVM 22.x | Ubuntu 22.04, libc++ | `clang23` |
| `c23` | C23 mode | Ubuntu 22.04, libc++ | |
| `clang16` | LLVM 16.0.0 | Ubuntu 22.04, libc++ | `clang23` |
| `clang17` | LLVM pre-17.0.0 | Ubuntu 22.04, libc++ | `clang23` |
| `clang18` | LLVM pre-18.0.0 | Ubuntu 22.04, libc++ | `clang23` |
| `clang19` | LLVM pre-19.0.0 | Ubuntu 22.04, libc++ | `clang23` |
| `clang20` | LLVM pre-20.0.0 | Ubuntu 22.04, libc++ | `clang23` |
| `gcc13` | GCC trunk 13.0 | Fedora 38 | `gcc16` |
| `gcc14` | GCC trunk 14.0 | Fedora 40 | `gcc16` |
| `gcc15` | GCC trunk 15.0 | Fedora 42 | `gcc16` |
| `intel` | Intel oneAPI 2023.x compilers | Fedora 38 | |
| `noremap` | C++ with `R_NO_REMAP` defined | Ubuntu 22.04 | |
| `ubuntu-gcc12` | ex r-devel-linux-x86_64-debian-gcc | Ubuntu 22.04 | `ubuntu-gcc16` |
