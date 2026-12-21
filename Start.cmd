@echo off
setlocal
chcp 65001 >nul
pushd "%~dp0"
if exist runtime\node.exe (
  runtime\node.exe windows.js
) else (
  where node >nul 2>nul || goto missing
  if not exist node_modules\playwright-core\package.json call npm ci --ignore-scripts --no-audit --no-fund
  node windows.js
)
goto end
:missing
echo Please download the Windows ZIP from Releases, or install Node.js 24.
:end
popd
pause
