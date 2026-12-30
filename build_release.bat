@echo off
chcp 65001 >nul
echo ======================================================
echo   工大研助手 (HIT Grad) 华为应用市场上架 Release 打包
echo ======================================================

if not defined DEVECO_HOME set "DEVECO_HOME=d:\Programs\Huawei\DevEco Studio"
if not exist "%DEVECO_HOME%\tools\hvigor\bin\hvigorw.bat" set "DEVECO_HOME=%ProgramFiles%\Huawei\DevEco Studio"
if not exist "%DEVECO_HOME%\tools\hvigor\bin\hvigorw.bat" (
    echo [错误] 未找到 DevEco Studio，请设置 DEVECO_HOME 后重试。
    pause
    exit /b 1
)

set "NODE_HOME=%DEVECO_HOME%\tools\node"
set "DEVECO_SDK_HOME=%DEVECO_HOME%\sdk"
set "JAVA_HOME=%DEVECO_HOME%\jbr"
set "PATH=%NODE_HOME%;%JAVA_HOME%\bin;%PATH%"

cd /d "%~dp0"

echo [1/2] 运行全部单元测试...
set "NODE_PATH=%DEVECO_HOME%\plugins\codelinter\node_modules"
node --test scripts\grad-eas.test.cjs scripts\market-intel.test.cjs scripts\v130-features.test.cjs scripts\hita-port.test.cjs scripts\research-hub.test.cjs
if errorlevel 1 (
    echo [错误] 单元测试失败，中止上架打包！
    pause
    exit /b 1
)

echo [2/2] 构建华为应用市场上架包 (product=store, buildMode=release, assembleApp)...
call "%DEVECO_HOME%\tools\hvigor\bin\hvigorw.bat" --mode project -p product=store -p buildMode=release assembleApp --no-daemon
if errorlevel 1 (
    echo [错误] Release 打包失败！
    pause
    exit /b 1
)

echo.
echo [完成] 产物目录：%cd%\build\outputs\store\
echo        若已为 store 产品绑定正式发布签名（.p12 / .cer / .p7b），将生成可直接上传
echo        AppGallery Connect 的签名 .app 文件；否则生成未签名 .app 供验证。
pause
