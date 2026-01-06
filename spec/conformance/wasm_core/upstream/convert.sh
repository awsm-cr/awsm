#!/bin/sh
set -eu

# NOTE:
# `wast2json` is invoked from the input directory (to resolve relative includes).
# That means any output paths must be absolute, otherwise they will be resolved
# relative to the input directory, not the original working directory.

# Convert an upstream WebAssembly spec test (.wast) into:
# - a JSON script file
# - one or more extracted module binaries (*.wasm)
#
# This uses WABT's `wast2json`.
#
# Usage:
#   spec/conformance/wasm_core/upstream/convert.sh /path/to/spec/test/core/i32.wast
#
# Output:
#   spec/conformance/wasm_core/generated/i32.json
#   spec/conformance/wasm_core/generated/i32.0.wasm
#   spec/conformance/wasm_core/generated/i32.1.wasm
#   ...
#
# Env:
#   OUT_DIR=spec/conformance/wasm_core/generated   (default)
#   WAST2JSON=wast2json                            (default)
#   WAST2JSON_FLAGS="..."                          (default: empty)

OUT_DIR="${OUT_DIR:-spec/conformance/wasm_core/generated}"
WAST2JSON="${WAST2JSON:-wast2json}"
WAST2JSON_FLAGS="${WAST2JSON_FLAGS:-}"

# Resolve OUT_DIR to an absolute path since we `cd` into the input directory
# before invoking `wast2json`.
OUT_DIR_ABS="$(cd "${OUT_DIR}" 2>/dev/null && pwd || true)"
if [ "${OUT_DIR_ABS}" = "" ]; then
  mkdir -p "${OUT_DIR}"
  OUT_DIR_ABS="$(cd "${OUT_DIR}" && pwd)"
fi

if [ "${1:-}" = "" ] || [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  echo "usage: $0 /path/to/test.wast"
  echo
  echo "Converts an upstream .wast test into JSON and extracted .wasm files."
  echo
  echo "env:"
  echo "  OUT_DIR=...          (default: ${OUT_DIR})"
  echo "  WAST2JSON=...        (default: ${WAST2JSON})"
  echo "  WAST2JSON_FLAGS=...  (default: empty)"
  exit 2
fi

INPUT_WAST="$1"

if [ ! -f "${INPUT_WAST}" ]; then
  echo "error: input file not found: ${INPUT_WAST}" 1>&2
  exit 1
fi

# Create output directory (already ensured above) and keep a relative OUT_DIR for display.
mkdir -p "${OUT_DIR}"

# Derive output base name from input file name
BASE="$(basename "${INPUT_WAST}")"
BASE="${BASE%.wast}"

OUT_JSON="${OUT_DIR_ABS}/${BASE}.json"

echo "Converting:"
echo "  input:  ${INPUT_WAST}"
echo "  output: ${OUT_JSON}"
echo "  outdir: ${OUT_DIR}"
echo

# Note:
# wast2json writes module binaries next to the JSON output, following "<jsonbase>.N.wasm".
# Example: OUT_JSON=.../i32.json => .../i32.0.wasm, .../i32.1.wasm, ...
#
# We want those to land in OUT_DIR, so we pass -o pointing into OUT_DIR.
# Many tests use includes/relative paths; run wast2json from the input directory to keep relative resolution sane.

INPUT_DIR="$(cd "$(dirname "${INPUT_WAST}")" && pwd)"
INPUT_FILE="$(basename "${INPUT_WAST}")"

# Run from input directory for correct relative include resolution.
# shellcheck disable=SC2086
(
  cd "${INPUT_DIR}"
  ${WAST2JSON} ${WAST2JSON_FLAGS} "${INPUT_FILE}" -o "${OUT_JSON}"
)

echo
echo "Done."
echo "Next:"
echo "  AWSM_WASM_SPEC_JSON=\"${OUT_JSON}\" crystal spec spec/conformance/wasm_core/runner_spec.cr"
