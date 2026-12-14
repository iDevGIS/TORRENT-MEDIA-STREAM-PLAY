# Put the page on the server: index.html, _/ and .well-known/ go to /opt/tmsp-link/web (Caddy serves it at link.idevgis.com,
# see PC-WRAP-LINK server/Caddyfile). Tests, tools and this README stay here.
# .well-known/assetlinks.json says which Android app may open this site's links (TMSP Deck, by its signing
# certificate): share links open in the app on a phone that has it. Caddy has to serve that one path as JSON.
#
#   pwsh link/tools/deploy.ps1 -Server <ssh host>      # or set TMSP_LINK_SSH
#
# The new files are unpacked beside the live folder and swapped in, so a browser never gets half of a version.
param([string]$Server = $env:TMSP_LINK_SSH)
$ErrorActionPreference = "Stop"
if (-not $Server) { throw "which server? -Server <ssh host>, or set TMSP_LINK_SSH" }
$link = Split-Path $PSScriptRoot -Parent
$version = (Select-String -Path "$link/_/version.js" -Pattern "VERSION = '([^']+)'").Matches[0].Groups[1].Value
$tar = Join-Path ([IO.Path]::GetTempPath()) "tmsp-link-web.tar.gz"
# Windows' own tar: started from Git Bash, "tar" is GNU tar, which takes C:\... for a remote host
& "$env:SystemRoot\System32\tar.exe" -czf $tar -C $link index.html _ .well-known
if ($LASTEXITCODE -ne 0) { throw "tar failed" }
scp -q -o BatchMode=yes $tar "${Server}:/tmp/tmsp-link-web.tar.gz"
if ($LASTEXITCODE -ne 0) { throw "upload failed" }
Remove-Item $tar
$remote = @'
set -eu
sudo rm -rf /opt/tmsp-link/web.new
sudo install -d -m 755 /opt/tmsp-link/web.new
sudo tar -xzf /tmp/tmsp-link-web.tar.gz -C /opt/tmsp-link/web.new --no-same-owner
sudo chown -R root:root /opt/tmsp-link/web.new
sudo chmod -R a+rX,go-w /opt/tmsp-link/web.new
test -f /opt/tmsp-link/web.new/index.html && test -f /opt/tmsp-link/web.new/_/app.js
sudo rm -rf /opt/tmsp-link/web.old
if [ -d /opt/tmsp-link/web ]; then sudo mv /opt/tmsp-link/web /opt/tmsp-link/web.old; fi
sudo mv /opt/tmsp-link/web.new /opt/tmsp-link/web
sudo rm -rf /opt/tmsp-link/web.old /tmp/tmsp-link-web.tar.gz
'@ -replace "`r", ""
ssh -o BatchMode=yes $Server $remote
if ($LASTEXITCODE -ne 0) { throw "deploy failed" }
Write-Host "TMSP Link $version is on $Server"
