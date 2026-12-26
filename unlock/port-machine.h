/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * Per-machine constants for the local UEFI port of the Windows GPU UNLOCK app.
 *
 * The values below are the WORKED EXAMPLE for the reference machine:
 *   ASUS ROG STRIX B650E-E GAMING WIFI (BIOS 4005), Ryzen 9 7950X (iGPU 1002:164e),
 *   EVGA GeForce RTX 3090 24 GiB (10de:2204 / 3842:3987, VBIOS 94.02.42.80.27).
 *
 * They are NOT a compatibility list. Every value is checked at boot and a wrong
 * value only makes the app refuse before any GPU write (see README "safety").
 *
 * To port to your own machine edit the values below, or better create a
 * git-ignored unlock/port-machine.local.h that defines the same macros; when it
 * exists it is included INSTEAD of the defaults below. docs/PORTING-GUIDE.md
 * explains where each value comes from.
 */
#pragma once

#if defined(__has_include)
#  if __has_include("port-machine.local.h")
#    include "port-machine.local.h"
#    define GU_PORT_MACHINE_LOCAL 1
#  endif
#endif

#ifndef GU_PORT_MACHINE_LOCAL
#define GU_PORT_MACHINE_NAME "reference: ASUS ROG STRIX B650E-E GAMING WIFI / EVGA RTX 3090"

/* ---- NVIDIA GPU (display function 0000:01:00.0) -------------------------- */
#define GU_BOARD_ID           0x220410deU   /* PCI vendor:device, config dword 0 */
#define GU_BOARD_SUBSYSTEM    0x39873842U   /* config dword 0x2c: subsys dev<<16 | subsys vendor */
#define GU_BAR0_BASE          0xde000000ULL /* config dword 0x10 with low 4 bits cleared */
#define GU_DEVICE_MEMORY_SIZE 0x6000U       /* MMIO 0x1183a4: usable framebuffer size in MiB */
#define GU_PROM_SHA256 \
  "d5c22baa858aca71dc1e425414fef1d8e5061f0f47e0273e2e2c707286331335" /* 1 MiB PROM at BAR0+0x300000 */

/* ---- Integrated GPU that owns the display console (monitor stays here) --- */
#define GU_AMD_ID             0x164e1002U   /* AMD iGPU config dword 0 */
#define GU_AMD_SUBSYSTEM      0x88771043U   /* AMD iGPU config dword 0x2c */
#define GU_AMD_BUS            13U           /* PCI bus number of the AMD iGPU (0x0d) */
#define GU_AMD_DISPLAY_ADR    0x80010301U   /* _ADR dword of the iGPU GOP display endpoint */

/* ---- GPT partition signature bytes (EFI_GUID memory order) --------------- */
/* Example placeholder: replace with the GPT GUID of your own dedicated FAT32 ESP
 * that holds this app (Data1 LE, Data2 LE, Data3 LE, then Data4 as printed).
 * PowerShell: (Get-Partition -DriveLetter U).Guid */
#define GU_UNLOCKESP_SIGNATURE \
  { 0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88,0x99,0xaa,0xbb,0xcc,0xdd,0xee,0xff,0x00 }
/* Example placeholder: replace with the GPT GUID of your Windows EFI System
 * Partition (PowerShell: (Get-Partition | Where-Object IsSystem).Guid). */
#define GU_WINDOWS_ESP_SIGNATURE \
  { 0x00,0xff,0xee,0xdd,0xcc,0xbb,0xaa,0x99,0x88,0x77,0x66,0x55,0x44,0x33,0x22,0x11 }
#endif
