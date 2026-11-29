$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path "$PSScriptRoot\..").Path
Set-Location $RepoRoot

function Invoke-Checked {
  param([string]$Label, [scriptblock]$Cmd)
  Write-Host "=== $Label ===" -ForegroundColor Cyan
  & $Cmd
  if ($LASTEXITCODE -ne 0) {
    throw "$Label failed with exit code $LASTEXITCODE"
  }
}

Invoke-Checked "1. Checking LuCI JS syntax with Node" {
  node --check "$RepoRoot\luci-app-dozor\htdocs\luci-static\resources\view\dozor\dashboard.js"
}

Invoke-Checked "2. Running JS unit tests (links + AmneziaVPN vpn://)" {
  node "$RepoRoot\tests\js-unit.js"
}

Write-Host "=== 3. Checking Docker availability ===" -ForegroundColor Cyan
$dockerOk = $false
$prevErr = $ErrorActionPreference
$ErrorActionPreference = "Continue"
docker ps 2>$null | Out-Null
if ($LASTEXITCODE -eq 0) {
  $dockerOk = $true
} else {
  $dockerExe = "C:\Program Files\Docker\Docker\Docker Desktop.exe"
  if (Test-Path $dockerExe) {
    Write-Host "Starting Docker Desktop..." -ForegroundColor Yellow
    Start-Process $dockerExe
    for ($i = 0; $i -lt 45; $i++) {
      Start-Sleep -Seconds 2
      docker ps 2>$null | Out-Null
      if ($LASTEXITCODE -eq 0) {
        Start-Sleep -Seconds 5
        docker ps 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) {
          $dockerOk = $true
          break
        }
      }
    }
  }
}
$ErrorActionPreference = $prevErr

if (-not $dockerOk) {
  throw "Docker daemon is not running or did not start in time."
}

Invoke-Checked "3b. Preparing pw-tools volume with static jq" {
  docker volume create pw-tools | Out-Null
  $cid = (docker create ghcr.io/jqlang/jq:latest).Trim()
  $tmpJq = Join-Path $env:TEMP "pw-jq-bin"
  docker cp "${cid}:/jq" $tmpJq
  docker rm -f $cid | Out-Null
  docker run --rm -v "${tmpJq}:/jq-src:ro" -v pw-tools:/out --entrypoint sh koalaman/shellcheck-alpine:stable -c "cp /jq-src /out/jq && chmod 755 /out/jq"
  Remove-Item -Force $tmpJq -ErrorAction SilentlyContinue
}

Invoke-Checked "4. Running lint.sh + unit.sh (shellcheck 0.11 + static jq + ash)" {
  docker run --rm --entrypoint sh -v pw-tools:/pw-tools:ro -e PATH="/pw-tools:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" -v "${RepoRoot}:/work" -w /work koalaman/shellcheck-alpine:stable -c "sh tests/lint.sh && sh tests/unit.sh"
}

Invoke-Checked "5. Running OpenWrt 24.10 rootfs test (opkg)" {
  docker run --rm -v pw-tools:/pw-tools:ro -e PATH="/pw-tools:/usr/sbin:/usr/bin:/sbin:/bin" -v "${RepoRoot}:/work" -w /work openwrt/rootfs:x86-64-openwrt-24.10 sh tests/docker-test.sh
}

Invoke-Checked "6. Running OpenWrt 25.12 rootfs test (apk)" {
  docker run --rm -v pw-tools:/pw-tools:ro -e PATH="/pw-tools:/usr/sbin:/usr/bin:/sbin:/bin" -v "${RepoRoot}:/work" -w /work openwrt/rootfs:x86-64-openwrt-25.12 sh tests/docker-test.sh
}

Write-Host "ALL LOCAL TESTS PASSED!" -ForegroundColor Green
