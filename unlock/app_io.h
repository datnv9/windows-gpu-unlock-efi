#pragma once
#include "port.h"
EFI_STATUS GuIoOpen(EFI_HANDLE Image,EFI_SYSTEM_TABLE *Table);
EFI_STATUS GuIoClose(VOID);
EFI_STATUS GuLoadAssets(VOID);
VOID GuReleaseAssets(VOID);
EFI_STATUS GuWriteRunFile(const CHAR16 *Name,const VOID *Data,UINTN Size);
BOOLEAN GuLogReady(VOID);
VOID GuConsole(const char *Text);
