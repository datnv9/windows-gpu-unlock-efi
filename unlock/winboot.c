/* GPL-2.0-only. Local UNLOCKESP port: chain-load Windows Boot Manager from the
 * pinned Windows ESP. Used only by the automatic build after the unlock step
 * has completed (or safely skipped) so the boot does not depend on firmware
 * fall-through behaviour. */
#include "port.h"
#include <Protocol/LoadedImage.h>
#include <Protocol/SimpleFileSystem.h>
#include <Protocol/DevicePath.h>
#include <Guid/FileInfo.h>

static EFI_GUID WinFsGuid=EFI_SIMPLE_FILE_SYSTEM_PROTOCOL_GUID;
static EFI_GUID WinPathGuid=EFI_DEVICE_PATH_PROTOCOL_GUID;
static EFI_GUID WinInfoGuid=EFI_FILE_INFO_ID;

/* Windows ESP signature bytes (GU_WINDOWS_ESP_SIGNATURE in port-machine.h; GPT GUID byte order). */
static const UINT8 WinEspSig[16]=GU_WINDOWS_ESP_SIGNATURE;

static BOOLEAN IsWinEsp(EFI_DEVICE_PATH_PROTOCOL *Path) {
  const UINT8 *p=(const UINT8 *)Path;UINTN total=0;
  if(!p)return FALSE;
  while(total+4<=4096) {
    UINTN n=(UINTN)p[total+2]+((UINTN)p[total+3]<<8);
    if(n<4 || n>4096-total)return FALSE;
    if(p[total]==4 && p[total+1]==1 && n>=42) {
      const UINT8 *sig=p+total+24;BOOLEAN eq=TRUE;
      for(UINTN i=0;i<16;i++)if(sig[i]!=WinEspSig[i])eq=FALSE;
      if(eq)return TRUE;
    }
    if(p[total]==0x7f)return FALSE;
    total+=n;
  }
  return FALSE;
}

EFI_STATUS GuBootWindows(EFI_HANDLE Image) {
  EFI_BOOT_SERVICES *bs=Gu.bs;
  EFI_HANDLE *handles=NULL;UINTN count=0;
  EFI_STATUS s=bs->LocateHandleBuffer(ByProtocol,&WinFsGuid,NULL,&count,&handles);
  if(EFI_ERROR(s) || !handles)return s;
  EFI_HANDLE vol=NULL;EFI_DEVICE_PATH_PROTOCOL *volPath=NULL;
  for(UINTN i=0;i<count;i++) {
    EFI_DEVICE_PATH_PROTOCOL *dp=NULL;
    if(EFI_ERROR(bs->HandleProtocol(handles[i],&WinPathGuid,(VOID **)&dp)) || !dp)continue;
    if(IsWinEsp(dp)){vol=handles[i];volPath=dp;break;}
  }
  if(!vol){bs->FreePool(handles);return EFI_NOT_FOUND;}
  EFI_SIMPLE_FILE_SYSTEM_PROTOCOL *fs=NULL;
  s=bs->HandleProtocol(vol,&WinFsGuid,(VOID **)&fs);
  if(EFI_ERROR(s) || !fs){bs->FreePool(handles);return EFI_UNSUPPORTED;}
  EFI_FILE_PROTOCOL *root=NULL,*file=NULL;
  s=fs->OpenVolume(fs,&root);
  if(EFI_ERROR(s) || !root){bs->FreePool(handles);return EFI_UNSUPPORTED;}
  s=root->Open(root,&file,L"\\EFI\\Microsoft\\Boot\\bootmgfw.efi",EFI_FILE_MODE_READ,0);
  if(EFI_ERROR(s) || !file){root->Close(root);bs->FreePool(handles);return EFI_NOT_FOUND;}
  union {EFI_FILE_INFO info;UINT8 bytes[512];} fi;UINTN infoSize=sizeof(fi);
  s=file->GetInfo(file,&WinInfoGuid,&infoSize,&fi);
  if(EFI_ERROR(s) || fi.info.FileSize==0 || fi.info.FileSize>32U*1024U*1024U) {
    file->Close(file);root->Close(root);bs->FreePool(handles);return EFI_DEVICE_ERROR;
  }
  UINTN fsize=(UINTN)fi.info.FileSize;VOID *buf=NULL;
  s=bs->AllocatePool(EfiLoaderData,fsize,&buf);
  if(EFI_ERROR(s) || !buf){file->Close(file);root->Close(root);bs->FreePool(handles);return EFI_OUT_OF_RESOURCES;}
  UINTN got=fsize;s=file->Read(file,&got,buf);
  file->Close(file);root->Close(root);
  if(EFI_ERROR(s) || got!=fsize){bs->FreePool(handles);return EFI_DEVICE_ERROR;}
  /* build Windows ESP volume path + \EFI\Microsoft\Boot\bootmgfw.efi + END */
  const UINT8 *vp=(const UINT8 *)volPath;UINTN vlen=0;
  while(vlen+4<=4096) {
    UINTN n=(UINTN)vp[vlen+2]+((UINTN)vp[vlen+3]<<8);
    if(n<4)break;
    if(vp[vlen]==0x7f)break;
    vlen+=n;
  }
  static const CHAR16 name[]=L"\\EFI\\Microsoft\\Boot\\bootmgfw.efi";
  UINTN nameBytes=sizeof(name); /* includes terminating NUL */
  UINTN nodeRaw=4+nameBytes;UINTN nodeLen=(nodeRaw+3U)&~3U;
  UINTN total=vlen+nodeLen+4;
  UINT8 *full=NULL;
  s=bs->AllocatePool(EfiLoaderData,total,(VOID **)&full);
  if(EFI_ERROR(s) || !full){bs->FreePool(handles);return EFI_OUT_OF_RESOURCES;}
  for(UINTN i=0;i<total;i++)full[i]=0;
  for(UINTN i=0;i<vlen;i++)full[i]=vp[i];
  UINT8 *node=full+vlen;
  node[0]=4;node[1]=4;node[2]=(UINT8)(nodeLen&0xff);node[3]=(UINT8)(nodeLen>>8);
  for(UINTN i=0;i<nameBytes;i++)node[4+i]=((const UINT8 *)name)[i];
  UINT8 *end=full+vlen+nodeLen;
  end[0]=0x7f;end[1]=0xff;end[2]=4;end[3]=0;
  EFI_HANDLE child=NULL;
  s=bs->LoadImage(FALSE,Image,(EFI_DEVICE_PATH_PROTOCOL *)full,buf,fsize,&child);
  bs->FreePool(full);bs->FreePool(buf);bs->FreePool(handles);
  if(EFI_ERROR(s) || !child)return s;
  UINTN exitSize=0;CHAR16 *exitData=NULL;
  s=bs->StartImage(child,&exitSize,&exitData);
  return s;
}
