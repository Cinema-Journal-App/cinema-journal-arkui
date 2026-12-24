#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${OHOS_DEVICE:?用 hdc list targets 确认测试设备后设置 OHOS_DEVICE}"
studio="${DEVECO_CLI_STUDIO_PATH:-/Applications/DevEco-Studio.app}/Contents"
export PATH="$studio/sdk/default/openharmony/toolchains:$studio/tools/ohpm/bin:$studio/tools/node/bin:$PATH"
if [[ "${1:-}" == --review ]]; then
    shift
    python3 scripts/test-project.py data
    exec python3 scripts/test_review.py "$@"
fi
if [[ "${1:-}" == --cinemas ]]; then
    shift
    python3 scripts/test-project.py data
    exec python3 scripts/test_cinemas.py "$@"
fi
if [[ "${1:-}" == --tickets ]]; then
    shift
    python3 scripts/test-project.py tickets
    exec python3 scripts/test_tickets.py "$@"
fi
if [[ "${1:-}" == --discovery ]]; then
    shift
    python3 scripts/test-project.py data
    exec python3 scripts/test_discovery.py "$@"
fi
if [[ "${1:-}" == --data ]]; then
    shift
    python3 scripts/test-project.py data
    exec python3 scripts/test_data.py "$@"
fi
python3 scripts/test-project.py uitest
devecocli device app install --device "$OHOS_DEVICE" --replace \
    "$PWD/build/uitest/entry/build/default/outputs/default/entry-default-unsigned.hap"
python3 scripts/test_ui.py "$@"
