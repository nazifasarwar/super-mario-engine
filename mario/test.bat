@echo off
rem Builds the test programs (run them inside DOSBox).
nasm -f bin -I src\ -I tests\ tests\testlog.asm -o TESTLOG.COM
nasm -f bin -I src\ -I tests\ tests\testp2.asm  -o TESTP2.COM
nasm -f bin -I src\ -I tests\ tests\testp3.asm  -o TESTP3.COM
nasm -f bin -I src\ -I tests\ tests\demo2.asm   -o DEMO2.COM
rem In DOSBox:  TESTLOG > R1.TXT   TESTP2 > R2.TXT   TESTP3 > R3.TXT   DEMO2
