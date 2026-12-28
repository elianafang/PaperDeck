#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$1
export DOTNET_ROOT="$stage/tools/dotnet" DOTNET_CLI_HOME="$stage/dhome" DOTNET_CLI_TELEMETRY_OPTOUT=1
run=$(mktemp -d "$stage/FLOW.XXXX")
refs=()
for lib in "$DOTNET_ROOT"/packs/Microsoft.NETCore.App.Ref/*/ref/net8.0/*.dll;do refs+=("-r:$lib");done
echo '{"runtimeOptions":{"tfm":"net8.0","framework":{"name":"Microsoft.NETCore.App","version":"8.0.0"}}}' >"$run/Test.runtimeconfig.json"
python3 - "$run" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])
s=Path('windows/Automation.cs').read_text()
s=s[:s.index('    static readonly string DataRoot')]+'    static readonly string DataRoot="'+str(p)+'/fake-data";\n'+s[s.index('    bool syncing'):]
s=s[:s.index('    static string ReadSecret')]+'''
    static string ReadSecret(string n)=>File.Exists(FileFor(n))?File.ReadAllText(FileFor(n)):System.Text.Json.JsonSerializer.Serialize(new {username="demo",password="fixture-only"});
    static void StoreSecret(string n,string v)=>File.WriteAllText(FileFor(n),v);
'''+s[s.index('    async Task Emit'):]
s=s.replace('Task.Delay(900)','Task.Delay(5)').replace('if(g!=generation||!loaded)continue;', 'if(g!=generation||!loaded)continue;')
base=Path('windows/PaperDeck.cs').read_text()
s=s.rstrip()[:-1]+base[base.index('    static string Target'):base.index('    async void Portal')]+'}'
(p/'Flow.cs').write_text(s)
PY
"$DOTNET_ROOT/dotnet" "$DOTNET_ROOT/sdk/8.0.428/Roslyn/bincore/csc.dll" -nologo -nowarn:0649,0169 -noconfig -nostdlib+ -out:"$run/Test.dll" "${refs[@]}" "$run/Flow.cs" windows/WidgetLayout.cs tests/WinFlowTest.cs
"$DOTNET_ROOT/dotnet" "$run/Test.dll" "$stage/win/assets"
