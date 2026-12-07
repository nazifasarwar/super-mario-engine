@echo off
rem Builds MARIO.COM from the modules in src\
nasm -f bin -I src\ src\mario.asm -o MARIO.COM
if errorlevel 1 goto failed
echo MARIO.COM built. In DOSBox type: MARIO
goto end
:failed
echo BUILD FAILED
:end
