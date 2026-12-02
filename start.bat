@echo off
chcp 936 >nul 2>nul
setlocal EnableDelayedExpansion
cd /d "%~dp0"

set "ROOT=%CD%"
set "VENV=%ROOT%\.venv"
set "PY=%VENV%\Scripts\python.exe"
set "PIP_INDEX=https://pypi.tuna.tsinghua.edu.cn/simple"
REM 与 Python 控制台输出、网页保持一致，避免中文乱码
set "PYTHONIOENCODING=gbk"

echo ================================================
echo   辰光 Agent 平台 - 一键启动
echo   数据库: SQLite    缓存: fakeredis  (无需 Docker)
echo ================================================
echo.

REM ==================== 1. 定位可用的 Python ====================
echo [1/5] 检查 Python 环境 ...
set "SYS_PY="
call :resolve_python
if not defined SYS_PY (
    echo.
    echo [错误] 未检测到可用的 Python，需要 3.10 或以上版本。
    echo        注意: Windows 应用商店里的 python.exe 只是占位符，不能使用。
    echo        请安装 Python 后重试，安装时务必勾选 "Add python.exe to PATH"。
    echo        下载地址: https://www.python.org/downloads/
    echo.
    pause
    exit /b 1
)
echo       使用解释器: !SYS_PY!

REM ==================== 2. 准备虚拟环境 ====================
call :ensure_venv
if errorlevel 1 (
    echo.
    echo [错误] 虚拟环境创建失败，请确认 Python 安装完整后重试。
    echo        可手动执行: "!SYS_PY!" -m venv "%VENV%"
    echo.
    pause
    exit /b 1
)
echo       虚拟环境就绪

REM ==================== 3. 安装后端依赖 ====================
echo [2/5] 检查后端依赖 ...
call :check_deps
if not errorlevel 1 goto deps_ready
echo       正在安装后端依赖，首次运行可能需要几分钟 ...
"%PY%" -m pip install -r requirements.txt -i "%PIP_INDEX%" --timeout 60 --retries 3
if errorlevel 1 (
    echo       镜像源安装失败，改用默认源重试 ...
    "%PY%" -m pip install -r requirements.txt
)
call :check_deps
if errorlevel 1 (
    echo.
    echo [错误] 后端依赖安装失败。可手动执行：
    echo        "%PY%" -m pip install -r requirements.txt -i %PIP_INDEX%
    echo.
    pause
    exit /b 1
)
:deps_ready
echo       依赖检查通过

REM ==================== 4. 准备数据库 ====================
echo [3/5] 准备数据库 ...
"%PY%" bootstrap_db.py
if errorlevel 1 (
    echo.
    echo [错误] 数据库初始化失败，请查看上方日志。
    pause
    exit /b 1
)

REM ==================== 5. 准备前端 ====================
echo [4/5] 检查前端环境 ...
set "NPM="
set "NODE_DIR="
call :resolve_npm
if not defined NPM (
    echo.
    echo [错误] 未检测到 Node.js / npm，需要 18 或以上版本。
    echo        请安装 Node.js 后重试: https://nodejs.org/
    echo        国内镜像: https://npmmirror.com/mirrors/node/
    echo.
    pause
    exit /b 1
)
REM npm 生成的 vite.cmd 需要 node 在 PATH 上，这里补进去
if exist "%NODE_DIR%node.exe" set "PATH=%NODE_DIR%;%PATH%"
if not exist "%ROOT%\app\node_modules\.bin\vite.cmd" (
    echo       正在安装前端依赖，首次运行请耐心等待 ...
    pushd "%ROOT%\app"
    call "%NPM%" install
    if errorlevel 1 (
        echo       默认源安装失败，改用国内镜像重试 ...
        call "%NPM%" install --registry=https://registry.npmmirror.com
    )
    popd
    if not exist "%ROOT%\app\node_modules\.bin\vite.cmd" (
        echo.
        echo [错误] 前端依赖安装失败，请检查网络或 Node.js 版本。
        pause
        exit /b 1
    )
) else (
    echo       前端依赖已就绪
)

REM ==================== 6. 启动服务 ====================
echo [5/5] 启动服务 ...

call :port_busy 8080
if "!BUSY!"=="1" (
    echo       端口 8080 已被占用，跳过后端启动，如需重启请先关闭已有窗口
) else (
    start "辰光Agent-后端 8080" /D "%ROOT%" cmd /k ""%PY%" -m uvicorn src.main:app --host 127.0.0.1 --port 8080"
    echo       后端启动中 ...
)

call :port_busy 5173
if "!BUSY!"=="1" (
    echo       端口 5173 已被占用，跳过前端启动，如需重启请先关闭已有窗口
) else (
    start "辰光Agent-前端 5173" /D "%ROOT%\app" cmd /k ""%NPM%" run dev"
    echo       前端启动中 ...
)

echo.
echo       等待服务就绪 ...
"%PY%" wait_ready.py 120
set "READY=!ERRORLEVEL!"

echo.
echo ================================================
echo   后端 API 文档: http://localhost:8080/docs
echo   健康检查:      http://localhost:8080/health
echo   前端界面:      http://localhost:5173
echo   默认账号:      admin / 123456
echo.
if "!READY!"=="0" (
    echo   启动完成，正在打开浏览器 ...
    start "" "http://localhost:5173"
) else (
    echo   部分服务未能就绪，请查看对应窗口中的错误日志排查。
)
echo.
echo   停止服务: 直接关闭对应的命令行窗口即可
echo ================================================
echo.
pause
exit /b 0

REM ==================== 子程序：查找 Python 解释器 ====================
:resolve_python
REM 1) 标准安装目录，用户级 / 系统级
if not defined SYS_PY for /d %%D in ("%LOCALAPPDATA%\Programs\Python\Python3*") do if not defined SYS_PY call :try_python_exe "%%~D\python.exe"
if not defined SYS_PY for /d %%D in ("%ProgramFiles%\Python3*") do if not defined SYS_PY call :try_python_exe "%%~D\python.exe"
if not defined SYS_PY for /d %%D in ("C:\Python3*") do if not defined SYS_PY call :try_python_exe "%%~D\python.exe"
REM 2) PATH 中的 python，自动跳过应用商店占位符
if not defined SYS_PY for /f "delims=" %%P in ('where python 2^>nul') do if not defined SYS_PY call :try_python_exe "%%P"
REM 3) py 启动器
if not defined SYS_PY call :try_py_launcher
if defined SYS_PY call :check_python_version
exit /b 0

:try_python_exe
if defined SYS_PY exit /b 0
set "CAND=%~1"
if not exist "%CAND%" exit /b 0
REM 跳过 Windows 应用商店占位符，运行它会弹出商店且无法执行
if not "!CAND:WindowsApps=!"=="!CAND!" exit /b 0
"%CAND%" -c "import sys" >nul 2>&1
if errorlevel 1 exit /b 0
set "SYS_PY=!CAND!"
exit /b 0

:try_py_launcher
set "LAUNCHER="
for /f "delims=" %%P in ('where py 2^>nul') do if not defined LAUNCHER set "LAUNCHER=%%P"
if not defined LAUNCHER if exist "%LOCALAPPDATA%\Programs\Python\Launcher\py.exe" set "LAUNCHER=%LOCALAPPDATA%\Programs\Python\Launcher\py.exe"
if not defined LAUNCHER exit /b 0
set "PY_PATH_FILE=%TEMP%\cg_py_path.txt"
if exist "%PY_PATH_FILE%" del /q "%PY_PATH_FILE%" >nul 2>&1
"%LAUNCHER%" -3 -c "import sys;open(r'%PY_PATH_FILE%','w').write(sys.executable)" >nul 2>&1
if not exist "%PY_PATH_FILE%" exit /b 0
set /p SYS_PY=<"%PY_PATH_FILE%"
del /q "%PY_PATH_FILE%" >nul 2>&1
exit /b 0

:check_python_version
"%SYS_PY%" -c "import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)" >nul 2>&1
if errorlevel 1 (
    echo       [警告] Python 版本低于 3.10，已忽略: !SYS_PY!
    set "SYS_PY="
)
exit /b 0

REM ==================== 子程序：校验/重建虚拟环境 ====================
:ensure_venv
if exist "%PY%" (
    "%PY%" -c "import sys" >nul 2>&1
    if not errorlevel 1 exit /b 0
)
echo       虚拟环境缺失或已损坏，正在重建 ...
if exist "%VENV%" rmdir /s /q "%VENV%"
"%SYS_PY%" -m venv "%VENV%"
if errorlevel 1 exit /b 1
if not exist "%PY%" exit /b 1
"%PY%" -c "import sys" >nul 2>&1
if errorlevel 1 exit /b 1
exit /b 0

REM ==================== 子程序：检查后端依赖是否齐全 ====================
:check_deps
"%PY%" -c "import fastapi, uvicorn, aiosqlite, fakeredis, alembic, sqlalchemy, pydantic_settings, loguru, redis, jwt, bcrypt, captcha, minio, PIL, yaml, httpx" >nul 2>&1
if errorlevel 1 exit /b 1
exit /b 0

REM ==================== 子程序：查找 npm ====================
:resolve_npm
for /f "delims=" %%P in ('where npm.cmd 2^>nul') do if not defined NPM set "NPM=%%P"
if not defined NPM if exist "%LOCALAPPDATA%\Programs\nodejs\npm.cmd" set "NPM=%LOCALAPPDATA%\Programs\nodejs\npm.cmd"
if not defined NPM if exist "%ProgramFiles%\nodejs\npm.cmd" set "NPM=%ProgramFiles%\nodejs\npm.cmd"
if not defined NPM exit /b 0
for %%A in ("%NPM%") do set "NODE_DIR=%%~dpA"
if exist "%NODE_DIR%node.exe" exit /b 0
REM npm 旁边没有 node.exe 时，要求 node 在 PATH 上
where node >nul 2>&1
if errorlevel 1 (
    set "NPM="
    set "NODE_DIR="
)
exit /b 0

REM ==================== 子程序：检查端口占用 ====================
:port_busy
set "BUSY=0"
netstat -ano | findstr /R /C:":%~1 .*LISTENING" >nul 2>&1
if not errorlevel 1 set "BUSY=1"
exit /b 0
