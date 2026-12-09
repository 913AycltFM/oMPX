#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
cd "${SCRIPT_DIR}"

# Generate test PCM if not present.
if [ ! -f input.pcm ]; then
  GENERATOR="${REPO_ROOT}/VostokRadioLite/test_pcm_gen.py"
  [ -f "${GENERATOR}" ] || {
    echo "[ERROR] PCM generator not found: ${GENERATOR}" >&2
    echo "[ERROR] Initialize the VostokRadioLite submodule before running this test." >&2
    exit 1
  }
  echo "Generating input.pcm..."
  python3 "${GENERATOR}"
  [ -f "${REPO_ROOT}/VostokRadioLite/test_stereo.pcm" ] || {
    echo "[ERROR] Expected generated PCM file was not created." >&2
    exit 1
  }
  mv "${REPO_ROOT}/VostokRadioLite/test_stereo.pcm" input.pcm
fi

# Create a default RadioText file.
if [ ! -f songtitle.txt ]; then
  echo "Test RadioText for oMPX composite encoder." > songtitle.txt
fi

# Build if needed and run the composite encoder.
make
./ompx-composite < input.pcm > composite.pcm

echo "Done. Output: composite.pcm (FM composite with stereo+RDS)"
