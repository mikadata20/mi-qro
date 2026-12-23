<#
.SYNOPSIS
    1-Click Release Builder for Mi-Qro Multi-Flavor Suite (APK & AAB).

.DESCRIPTION
    Builds release Android APK and/or Play Store AAB packages for:
      - miqro    (Mi-Qro    | com.ngabar.app)
      - mihafiz  (Mi-Hafiz  | com.ngabar.hafiz)
      - mipray   (Mi-Pray   | com.ngabar.pray)
      - mistudio (Mi-Studio | com.ngabar.studio)
      - full     (Mi-Qro Super-App | com.ngabar.app)

    Copies all built artifacts into: dist\<flavor>\

.EXAMPLE
    .\scripts\build_flavors.ps1
    .\scripts\build_flavors.ps1 -Flavor mihafiz -Format both
    .\scripts\build_flavors.ps1 -Flavor all -Format aab
#>
param(
    [ValidateSet("all", "miqro", "mihafiz", "mipray", "mistudio", "full")]
    [string]$Flavor = "all",

    [ValidateSet("both", "apk", "aab")]
    [string]$Format = "both"
)

$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $RepoRoot

try {
    $pubspec = Get-Content (Join-Path $RepoRoot "pubspec.yaml") -Raw
    $versionMatch = [regex]::Match($pubspec, '(?m)^version:\s*([^\s+]+)')
    $version = if ($versionMatch.Success) { $versionMatch.Groups[1].Value } else { "1.0.0" }

    $flavorDefs = @{
        "miqro"    = @{ Name = "Mi-Qro";    Entry = "lib/main_miqro.dart" }
        "mihafiz"  = @{ Name = "Mi-Hafiz";  Entry = "lib/main_mihafiz.dart" }
        "mipray"   = @{ Name = "Mi-Pray";   Entry = "lib/main_mipray.dart" }
        "mistudio" = @{ Name = "Mi-Studio"; Entry = "lib/main_mistudio.dart" }
        "full"     = @{ Name = "Mi-Qro-Full"; Entry = "lib/main.dart" }
    }

    $targets = if ($Flavor -eq "all") {
        @("miqro", "mihafiz", "mipray", "mistudio")
    } else {
        @($Flavor)
    }

    $distRoot = Join-Path $RepoRoot "dist"
    New-Item -ItemType Directory -Force -Path $distRoot | Out-Null

    $summary = @()

    foreach ($f in $targets) {
        $def = $flavorDefs[$f]
        $appName = $def.Name
        $entry = $def.Entry
        $outDir = Join-Path $distRoot $f
        New-Item -ItemType Directory -Force -Path $outDir | Out-Null

        Write-Host ""
        Write-Host "============================================================" -ForegroundColor Cyan
        Write-Host " Building $appName (flavor=$f, version=$version, format=$Format)" -ForegroundColor Cyan
        Write-Host "============================================================" -ForegroundColor Cyan

        if ($Format -eq "both" -or $Format -eq "apk") {
            & flutter build apk --release --flavor $f -t $entry --dart-define="APP_FLAVOR=$f"
            if ($LASTEXITCODE -ne 0) { throw "APK build failed for flavor $f" }

            $srcApk = Join-Path $RepoRoot "build\app\outputs\flutter-apk\app-$f-release.apk"
            $dstApk = Join-Path $outDir "$appName-v$version.apk"
            Copy-Item -Force $srcApk $dstApk
            $sizeMb = [math]::Round((Get-Item $dstApk).Length / 1MB, 2)
            $summary += [PSCustomObject]@{ Flavor = $f; Type = "APK"; File = $dstApk; SizeMB = $sizeMb }
        }

        if ($Format -eq "both" -or $Format -eq "aab") {
            $srcAab = Join-Path $RepoRoot "build\app\outputs\bundle\${f}Release\app-$f-release.aab"
            $aabStartTime = Get-Date
            & flutter build appbundle --release --flavor $f -t $entry --dart-define="APP_FLAVOR=$f"
            $aabExit = $LASTEXITCODE
            $freshAab = (Test-Path $srcAab) -and ((Get-Item $srcAab).LastWriteTime -ge $aabStartTime.AddSeconds(-2))
            if ($aabExit -ne 0 -and -not $freshAab) {
                throw "AAB build failed for flavor $f"
            }
            if ($aabExit -ne 0 -and $freshAab) {
                Write-Warning "Gradle built $srcAab cleanly, but Flutter's post-build apkanalyzer check exited $aabExit (install Android SDK Command-line Tools in Android Studio SDK Manager to silence this check)."
            }

            $dstAab = Join-Path $outDir "$appName-v$version.aab"
            Copy-Item -Force $srcAab $dstAab
            $sizeMb = [math]::Round((Get-Item $dstAab).Length / 1MB, 2)
            $summary += [PSCustomObject]@{ Flavor = $f; Type = "AAB"; File = $dstAab; SizeMB = $sizeMb }
        }

        # Reclaim intermediate Gradle disk space when building multiple flavors sequentially
        if ($targets.Count -gt 1) {
            $interm = Join-Path $RepoRoot "build\app\intermediates"
            if (Test-Path $interm) {
                Remove-Item -Recurse -Force $interm -ErrorAction SilentlyContinue
            }
        }
    }

    Write-Host ""
    Write-Host "=== BUILD SUMMARY ===" -ForegroundColor Green
    $summary | Format-Table -AutoSize
}
finally {
    Pop-Location
}
