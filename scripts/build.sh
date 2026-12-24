#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -f ../yingjian-core/dist/harmony/index.d.ts ]]; then
    (cd ../yingjian-core && scripts/build-harmony.sh --build-only)
fi
python3 scripts/prepare.py
if [[ -n "${DEVECO_CLI_STUDIO_PATH:-}" ]]; then
    export PATH="$DEVECO_CLI_STUDIO_PATH/Contents/tools/ohpm/bin:$DEVECO_CLI_STUDIO_PATH/Contents/tools/node/bin:$PATH"
fi
ohpm install
devecocli build "$@"
