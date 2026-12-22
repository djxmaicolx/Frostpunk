#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <commdlg.h>
#include <stdio.h>

int WINAPI wWinMain(HINSTANCE instance,HINSTANCE previous,PWSTR args,int show) {
    wchar_t base[MAX_PATH], game[MAX_PATH]=L"", python[MAX_PATH], cmd[4*MAX_PATH];
    DWORD n=GetModuleFileNameW(NULL,base,MAX_PATH);
    if (!n || n>=MAX_PATH-40 || !wcsrchr(base,L'\\')) goto failed;
    *wcsrchr(base,L'\\')=0;
    swprintf(python,MAX_PATH,L"%ls\\Runtime\\python.exe",base);
    OPENFILENAMEW of={0};
    of.lStructSize=sizeof(of);
    of.lpstrFile=game;
    of.nMaxFile=MAX_PATH;
    of.lpstrTitle=L"FrostEditor · Selecciona Frostpunk.exe de Steam (solo lectura)";
    of.lpstrFilter=L"Frostpunk Steam 1.6.2\0Frostpunk.exe\0\0";
    of.Flags=OFN_FILEMUSTEXIST|OFN_PATHMUSTEXIST|OFN_NOCHANGEDIR;
    if (!GetOpenFileNameW(&of)) return 0;
    swprintf(cmd,4*MAX_PATH,L"\"%ls\" -IB -X utf8 \"%ls\\Runtime\\editor.py\" \"%ls\"",python,base,game);
    STARTUPINFOW start={.cb=sizeof(start)};
    PROCESS_INFORMATION child={0};
    if (!CreateProcessW(python,cmd,NULL,NULL,FALSE,CREATE_NO_WINDOW,NULL,base,&start,&child)) goto failed;
    CloseHandle(child.hThread);
    WaitForSingleObject(child.hProcess,INFINITE);
    DWORD code=1;
    GetExitCodeProcess(child.hProcess,&code);
    CloseHandle(child.hProcess);
    if (!code)return 0;
failed:
    MessageBoxW(NULL,L"Comprueba la carpeta de Frostpunk 1.6.2 (Steam 20303936) y extrae el ZIP completo. Usa Diagnosticar.cmd para ver el error.",L"FrostEditor",MB_ICONERROR);
    return 1;
}