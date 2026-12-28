#!/bin/bash
# usage: build.sh <Managed dir of a DISPOSABLE build copy> <scratch dir>
set -e
here=$(cd "$(dirname "$0")" && pwd -W); M=$1; W=$2; mkdir -p "$W"
csc="$(ls -d "/c/Program Files/dotnet/sdk/9.0.3"*/Roslyn/bincore/csc.dll | tail -1)"
[ -f "$M/Assembly-CSharp.dll.orig" ] && cp "$M/Assembly-CSharp.dll.orig" "$M/Assembly-CSharp.dll"
{ echo "-nologo -nostdlib+ -noconfig -target:library -langversion:9 -nowarn:1701,1702,0618 -out:\"$M/RefDriver.dll\" \"$here/RefDriver.cs\""
  for d in "$M"/*.dll; do case "$d" in */RefDriver.dll) ;; *) echo "-r:\"$d\"";; esac; done; } > "$W/driver.rsp"
dotnet "$(cygpath -w "$csc")" "@$W/driver.rsp"
[ -f "$W/patcher/patcher.dll" ] || { mkdir -p "$W/src"; cp "$here"/patcher/* "$W/src/"; dotnet build "$W/src/patcher.csproj" -o "$W/patcher" -v q --nologo; }
dotnet "$W/patcher/patcher.dll" "$M"
