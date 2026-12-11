#!/usr/bin/env bash
set -euo pipefail

case "$(uname -s)" in
  Darwin)
    deveco=${DEVECO_HOME:-/Applications/DevEco-Studio.app/Contents}
    java_dir=jbr/Contents/Home
    node_dir=tools/node/bin
    ;;
  MINGW*|MSYS*)
    java_dir=jbr
    node_dir=tools/node
    if [[ -n "${DEVECO_HOME:-}" ]]; then
      deveco=$(cygpath -u "$DEVECO_HOME")
    else
      program_files=${ProgramW6432:-${PROGRAMFILES:-C:/Program Files}}
      deveco="$(cygpath -u "$program_files")/Huawei/DevEco Studio"
      if [[ ! -d "$deveco" ]]; then
        deveco=/d/Huawei/DevEco\ Studio
      fi
    fi
    ;;
  *)
    echo 'Use macOS or Git Bash on Windows to run the DevEco build.' >&2
    exit 1
    ;;
esac

export DEVECO_SDK_HOME="${DEVECO_SDK_HOME:-$deveco/sdk}"
export JAVA_HOME="$deveco/$java_dir"
export PATH="$JAVA_HOME/bin:$deveco/$node_dir:$deveco/tools/ohpm/bin:$deveco/tools/hvigor/bin:$PATH"
hvigor="$deveco/tools/hvigor/bin/hvigorw"
if [[ ! -d "$DEVECO_SDK_HOME" || ! -x "$JAVA_HOME/bin/java" || ! -f "$hvigor" ]] ||
   ! command -v ohpm >/dev/null || ! command -v node >/dev/null; then
  echo 'DevEco tools or SDK missing. Set DEVECO_HOME and DEVECO_SDK_HOME for this installation.' >&2
  exit 1
fi

if command -v cygpath >/dev/null; then
  # The SDK and JBR are used by native Windows processes.
  export DEVECO_SDK_HOME="$(cygpath -am "$DEVECO_SDK_HOME")"
  export JAVA_HOME="$(cygpath -am "$JAVA_HOME")"
fi

cd "$(dirname "${BASH_SOURCE[0]}")/../../TogetherKeepHarmony"
build_mode=debug
case "${BETA_RELEASE:-0}" in
  1)
    node ../.github/ci/prepare-harmony-release.js
    build_mode=release
    ;;
  0|'') ;;
  *)
    echo 'BETA_RELEASE must be 0 or 1.' >&2
    exit 1
    ;;
esac

bash "$hvigor" assembleHap --mode module -p product=default -p buildMode="$build_mode" --no-daemon
