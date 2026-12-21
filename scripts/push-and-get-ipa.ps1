#requires -Version 5.1
<#
  一键：建 GitHub 仓库 → 推送 → 跑 Build SkyTuneLab 工作流 → 下载 SkyTuneLab-unsigned.ipa

  前置：
    - 已安装 git 与 GitHub CLI（winget install --id GitHub.cli）
    - 首次会调用 gh auth login 让你在浏览器登录 GitHub

  用法（在本文件所在目录上一级，或用绝对路径）：
    powershell -ExecutionPolicy Bypass -File scripts\push-and-get-ipa.ps1 -RepoName SkyTuneLab
    powershell -ExecutionPolicy Bypass -File scripts\push-and-get-ipa.ps1 -RepoName SkyTuneLab -Visibility public
#>
param(
  [Parameter(Mandatory = $true)][string]$RepoName,
  [ValidateSet("private", "public")][string]$Visibility = "private",
  [string]$Owner = ""
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
  Write-Host "找不到 git，请先安装 Git for Windows。" -ForegroundColor Red
  exit 1
}
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
  Write-Host "找不到 gh（GitHub CLI）。请先运行： winget install --id GitHub.cli" -ForegroundColor Yellow
  exit 1
}

gh auth status *> $null
if ($LASTEXITCODE -ne 0) {
  Write-Host "需要登录 GitHub（浏览器里完成）..." -ForegroundColor Cyan
  gh auth login --hostname github.com --git-protocol https --web
}

$repoArg = if ($Owner) { "$Owner/$RepoName" } else { $RepoName }

gh repo view $repoArg *> $null
if ($LASTEXITCODE -ne 0) {
  Write-Host "创建仓库 $repoArg 并推送..." -ForegroundColor Cyan
  gh repo create $repoArg --$Visibility --source=. --remote=origin --push
} else {
  if (-not (git remote get-url origin 2>$null)) {
    git remote add origin "https://github.com/$repoArg.git"
  }
  git push -u origin main
}

Write-Host "等待 Actions 运行并下载产物..." -ForegroundColor Cyan
Start-Sleep -Seconds 6
$runId = (gh run list --workflow "skytunelab-build.yml" --limit 1 --json databaseId --jq ".[0].databaseId") 2>$null
if (-not $runId) {
  gh workflow run "skytunelab-build.yml"
  Start-Sleep -Seconds 6
  $runId = (gh run list --workflow "skytunelab-build.yml" --limit 1 --json databaseId --jq ".[0].databaseId")
}
Write-Host "run id = $runId"
gh run watch $runId --exit-status

Remove-Item -Recurse -Force ipa-output -ErrorAction SilentlyContinue
gh run download $runId -n SkyTuneLab-ipa -D ipa-output
$ipa = Get-ChildItem ipa-output -Recurse -Filter *.ipa | Select-Object -First 1
if ($ipa) {
  Copy-Item $ipa.FullName "SkyTuneLab-unsigned.ipa" -Force
  Write-Host "完成：SkyTuneLab-unsigned.ipa" -ForegroundColor Green
  Write-Host "下一步：用 Sideloadly 把该 ipa 用你的 Apple ID 签到 iPad（免费签名 7 天过期）。"
} else {
  Write-Host "未找到 ipa 产物，请到 Actions 页面查看日志。" -ForegroundColor Yellow
}
