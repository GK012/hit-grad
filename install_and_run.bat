@echo off
chcp 65001 >nul
echo ============================================
echo   工大研助手 (HIT Grad) 编译并安装到鸿蒙设备
echo ============================================

if not defined DEVECO_HOME set "DEVECO_HOME=d:\Programs\Huawei\DevEco Studio"
if not exist "%DEVECO_HOME%\tools\hvigor\bin\hvigorw.bat" set "DEVECO_HOME=%ProgramFiles%\Huawei\DevEco Studio"
if not exist "%DEVECO_HOME%\tools\hvigor\bin\hvigorw.bat" (
    echo [错误] 未找到 DevEco Studio，请设置 DEVECO_HOME 后重试。
    pause
    exit /b 1
)

set "HDC_PATH=%DEVECO_HOME%\sdk\default\openharmony\toolchains\hdc.exe"
set "NODE_HOME=%DEVECO_HOME%\tools\node"
set "DEVECO_SDK_HOME=%DEVECO_HOME%\sdk"
set "JAVA_HOME=%DEVECO_HOME%\jbr"
set "PATH=%NODE_HOME%;%JAVA_HOME%\bin;%PATH%"

cd /d "%~dp0"

echo [1/3] 编译 HAP...
call "%DEVECO_HOME%\tools\hvigor\bin\hvigorw.bat" --mode module -p product=default assembleHap --no-daemon
if errorlevel 1 (
    echo [错误] 编译失败，请检查报错！
    pause
    exit /b 1
)

if not exist "%~dp0entry\build\default\outputs\default\entry-default-signed.hap" (
    echo.
    echo [提示] 已成功生成未签名 HAP：
    echo        %~dp0entry\build\default\outputs\default\entry-default-unsigned.hap
    echo [提示] 请用 DevEco Studio 打开本目录，在 File - Project Structure - Signing Configs
    echo        勾选 Automatically generate signature 配置本机签名后即可直接 Run 到手机。
    pause
    exit /b 0
)

echo [2/3] 检测已连接鸿蒙设备...
"%HDC_PATH%" list targets
if errorlevel 1 (
    echo [错误] 未检测到设备，请连接手机并开启 USB 调试。
    pause
    exit /b 1
)

echo [3/3] 安装并启动工大研助手...
"%HDC_PATH%" install -r "%~dp0entry\build\default\outputs\default\entry-default-signed.hap"
if errorlevel 1 (
    echo [错误] 安装失败！
    pause
    exit /b 1
)

"%HDC_PATH%" shell aa start -a EntryAbility -b cn.hit.gradassistant
echo [完成] 安装并启动成功！
pause
