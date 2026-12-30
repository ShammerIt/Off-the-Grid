@echo off
setlocal
rem Use a Visual Studio 2022 x64 Native Tools command prompt.
where cl.exe >nul 2>&1 || (echo Run from an x64 Native Tools command prompt. & exit /b 1)
if /i not "%VSCMD_ARG_TGT_ARCH%"=="x64" (echo Select the x64 target. & exit /b 1)
pushd "%~dp0" || exit /b 1
if not exist build mkdir build
if not exist build\plugins mkdir build\plugins
pushd build || (popd & exit /b 1)
call :compile
set "result=%errorlevel%"
popd
popd
exit /b %result%

:compile
lib /nologo /machine:x64 /def:..\sdk\ViceHook.def /out:ViceHook.lib || exit /b 1
set "opts=/nologo /std:c++20 /EHsc /O2 /MT /I..\sdk"
cl %opts% /LD ..\bridge.cpp ..\native_wardrobe.cpp ViceHook.lib /link /OUT:rolling_home_native_wardrobe.asi || exit /b 1
cl %opts% /utf-8 /LD ..\pantry.cpp ViceHook.lib /link /OUT:rolling_home_pantry.asi || exit /b 1
cl %opts% /utf-8 /LD ..\tent.cpp ViceHook.lib user32.lib gdi32.lib /link /OUT:off_the_grid_tent.asi /IMPLIB:tent.lib || exit /b 1
cl %opts% /utf-8 /DRH_TEST ..\pantry.cpp ViceHook.lib /Fe:check_pantry.exe || exit /b 1
check_pantry.exe || exit /b 1
cl %opts% /utf-8 /DRH_TEST ..\tent.cpp /Fe:check_tent.exe || exit /b 1
check_tent.exe || exit /b 1
cl %opts% /utf-8 ..\checkslot.cpp gdi32.lib user32.lib /Fe:checkslot.exe || exit /b 1
copy /y rolling_home_native_wardrobe.asi plugins\off_the_grid_native_wardrobe.asi >nul || exit /b 1
copy /y rolling_home_pantry.asi plugins\off_the_grid_pantry.asi >nul || exit /b 1
copy /y off_the_grid_tent.asi plugins\off_the_grid_tent.asi >nul || exit /b 1
echo Pantry and tent tests passed. Plugins are in native\build\plugins.
exit /b 0
