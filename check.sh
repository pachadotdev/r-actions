#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PACKAGE_DIR="${PACKAGE_DIR:-$SCRIPT_DIR/ractionsdemo}"
RESULTS_DIR="${CHECK_RESULTS_DIR:-$SCRIPT_DIR/check-results}"
PACKAGE_DIR="$(realpath "$PACKAGE_DIR")"
RESULTS_DIR="$(mkdir -p "$RESULTS_DIR" && realpath "$RESULTS_DIR")"

STANDARD_IMAGES=(ubuntu-clang ubuntu-gcc16 ubuntu-next ubuntu-release)
EXTRA_IMAGES=(
  atlas clang-asan clang-ubsan clang23 donttest gcc16 gcc-asan lto mkl
  nold nosuggests rchk valgrind
)

usage() {
  echo "Usage: $0 [--extra | IMAGE...]" >&2
  echo "Run the standard CRAN-like image matrix, all extra images, or selected images." >&2
}

if ! command -v docker >/dev/null 2>&1; then
  echo "docker is required to run the CRAN checks locally." >&2
  exit 1
fi
if [[ ! -f "$PACKAGE_DIR/DESCRIPTION" ]]; then
  echo "No package DESCRIPTION found in $PACKAGE_DIR" >&2
  exit 1
fi

if [[ $# -eq 0 ]]; then
  IMAGES=("${STANDARD_IMAGES[@]}")
elif [[ "$1" == "--extra" && $# -eq 1 ]]; then
  IMAGES=("${EXTRA_IMAGES[@]}")
else
  if [[ "$1" == -* ]]; then
    usage
    exit 2
  fi
  IMAGES=("$@")
fi

is_extra_image() {
  local image
  for image in "${EXTRA_IMAGES[@]}"; do
    [[ "$image" == "$1" ]] && return 0
  done
  return 1
}

run_check() {
  local image="$1"
  local image_found=false
  local candidate
  for candidate in "${STANDARD_IMAGES[@]}" "${EXTRA_IMAGES[@]}"; do
    [[ "$image" == "$candidate" ]] && image_found=true
  done
  if [[ "$image_found" != true ]]; then
    echo "Unknown image: $image" >&2
    return 2
  fi

  local result_dir="$RESULTS_DIR/$image"
  mkdir -p "$result_dir"
  echo "==============================="
  echo "CRAN-like check: $image"
  echo "Results: $result_dir"
  echo "==============================="

  local -a docker_env=(-e R_KEEP_PKG_SOURCE=yes -e CHECK_IMAGE="$image")
  if is_extra_image "$image"; then
    docker_env+=(-e NOT_CRAN=true)
  fi

  docker run --rm --init -i \
    "${docker_env[@]}" \
    -v "$PACKAGE_DIR:/source" \
    -v "$result_dir:/results" \
    "ghcr.io/r-hub/containers/$image:latest" \
    bash -s 2>&1 <<'CONTAINER_SCRIPT'
set -euo pipefail
work_dir="$(mktemp -d)"
cleanup() {
  local status=$?
  if (( status != 0 )); then
    for log in "$work_dir"/*.Rcheck/00install.out; do
      if [[ -f "$log" ]]; then
        cp -- "$log" /results/install.log || true
      fi
    done
  fi
  rm -rf -- "$work_dir"
}
trap cleanup EXIT
cd "$work_dir"
rm -f /results/install.log
package_dir=/source

Rscript --vanilla - "$CHECK_IMAGE" 2>&1 <<'R_DEPENDENCIES' | tee /results/run.log
args <- commandArgs(TRUE)
image <- args[[1]]
if (image %in% c("atlas", "gcc16", "gcc-asan", "mkl", "nosuggests", "valgrind")) {
  options(repos = c(CRAN = "https://cloud.r-project.org"),
          pkgType = "source")
} else if (!length(getOption("repos")) || "@CRAN@" %in% getOption("repos")) {
  options(repos = c(CRAN = "https://cloud.r-project.org"))
}
lib <- Sys.getenv("R_LIBS_USER")
dir.create(lib, recursive = TRUE, showWarnings = FALSE)
.libPaths(c(lib, .libPaths()))
desc <- read.dcf(file.path("/source", "DESCRIPTION"))
fields <- c("Depends", "Imports", "LinkingTo", "Suggests")
if (image == "nosuggests") fields <- setdiff(fields, "Suggests")
if (image == "rchk") fields <- "LinkingTo"
raw <- unlist(strsplit(desc[1, intersect(fields, colnames(desc))], ","))
packages <- unique(trimws(sub("\\s*\\(.*", "", raw)))
packages <- setdiff(packages[nzchar(packages)], "R")
if (length(packages)) {
  install.packages(packages, lib = lib, dependencies = NA)
  missing <- setdiff(packages, rownames(installed.packages()))
  if (length(missing)) stop("Installation failed: ", paste(missing, collapse = ", "))
}
R_DEPENDENCIES

build_args=(--no-manual)
if [[ "$CHECK_IMAGE" == nosuggests || "$CHECK_IMAGE" == rchk ]]; then
  build_args+=(--no-build-vignettes)
fi
R CMD build "${build_args[@]}" "$package_dir" 2>&1 | tee /results/build.log
tarball="$(Rscript -e 'd <- read.dcf(commandArgs(TRUE)[1]); cat(paste0(d[1, "Package"], "_", d[1, "Version"], ".tar.gz"))' "$package_dir/DESCRIPTION")"
test -f "$tarball"

if [[ "$CHECK_IMAGE" == rchk ]]; then
  tar -xzf "$tarball"
  package="$(Rscript -e 'cat(sub("_[^_]+[.]tar[.]gz$", "", commandArgs(TRUE)[1]))' "$tarball")"
  cd "$package"
  rchk.sh 2>&1 | tee /results/rchk.log
else
  args=(--as-cran --no-manual)
  if [[ "$CHECK_IMAGE" == nosuggests ]]; then
    args+=(--ignore-vignettes)
  fi
  read -r -a image_args <<< "${CHECK_ARGS:-}"
  R CMD check "${args[@]}" "${image_args[@]}" "$tarball" 2>&1 | tee /results/check.log
  if grep -Eq '^Status:.*[0-9]+ (ERROR|WARNING)' ./*.Rcheck/00check.log; then
    exit 1
  fi
  if [[ "$CHECK_IMAGE" == valgrind ]] &&
     grep -REq '==[0-9]+== ERROR SUMMARY: [1-9][0-9]* error' ./*.Rcheck; then
    exit 1
  fi
fi
CONTAINER_SCRIPT
}

failed=0
for image in "${IMAGES[@]}"; do
  if ! run_check "$image"; then
    echo "Check failed: $image" >&2
    failed=1
  fi
done

exit "$failed"
