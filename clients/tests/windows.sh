#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$1
export DOTNET_ROOT="$stage/tools/dotnet" DOTNET_CLI_HOME="$stage/dhome" DOTNET_CLI_TELEMETRY_OPTOUT=1
run=$(mktemp -d "$stage/RUN.XXXX")
refs=()
for lib in "$DOTNET_ROOT"/packs/Microsoft.NETCore.App.Ref/*/ref/net8.0/*.dll;do refs+=("-r:$lib");done
echo '{"runtimeOptions":{"tfm":"net8.0","framework":{"name":"Microsoft.NETCore.App","version":"8.0.0"}}}' >"$run/Test.runtimeconfig.json"
for build in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32;do
 sed "s/int Build=32/int Build=$build/" "$stage/Publisher.cs" >"$run/TestPub.cs"
 "$DOTNET_ROOT/dotnet" "$DOTNET_ROOT/sdk/8.0.428/Roslyn/bincore/csc.dll" -nologo -noconfig -nostdlib+ -out:"$run/Test.dll" "${refs[@]}" windows/Release.cs "$run/TestPub.cs" tests/WinUpdateTest.cs
 "$DOTNET_ROOT/dotnet" "$run/Test.dll" ../site/releases/PaperDeck-1.0.0-windows-x64.zip dist/PaperDeck-1.2.29-r2-windows-x64.zip dist/windows.txt "$run/$build"
done
