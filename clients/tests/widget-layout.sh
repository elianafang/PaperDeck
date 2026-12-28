#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$1
export DOTNET_ROOT="$stage/tools/dotnet" DOTNET_CLI_HOME="$stage/dhome" DOTNET_CLI_TELEMETRY_OPTOUT=1
run=$(mktemp -d "$stage/WIDGET.XXXX")
refs=()
for lib in "$DOTNET_ROOT"/packs/Microsoft.NETCore.App.Ref/*/ref/net8.0/*.dll;do refs+=("-r:$lib");done
echo '{"runtimeOptions":{"tfm":"net8.0","framework":{"name":"Microsoft.NETCore.App","version":"8.0.0"}}}' >"$run/Test.runtimeconfig.json"
"$DOTNET_ROOT/dotnet" "$DOTNET_ROOT/sdk/8.0.428/Roslyn/bincore/csc.dll" -nologo -noconfig -nostdlib+ -out:"$run/Test.dll" "${refs[@]}" windows/WidgetLayout.cs tests/WidgetLayoutTest.cs
"$DOTNET_ROOT/dotnet" "$run/Test.dll"
