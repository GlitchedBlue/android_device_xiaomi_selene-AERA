# Copyright (C) 2026 AERA Recovery Project contributors
# SPDX-License-Identifier: Apache-2.0
#
# AERA Recovery board configuration for the Xiaomi Redmi 10 (selene).
#
# Hardware base: MediaTek MT6768 / Helio G88, 4.14 kernel, A/B slots,
# dynamic partitions, recovery-as-boot (there is no dedicated recovery
# partition on this device).
#
# Structure adapted from:
#   AERA-Recovery/android_device_xiaomi_chiron-AERA (aera-16.0)
#   PitchBlackRecoveryProject/android_device_xiaomi_selene-pbrp (android-12.1-S)

DEVICE_PATH := device/xiaomi/selene

# ---------------------------------------------------------------------------
# Build compatibility
# ---------------------------------------------------------------------------
ALLOW_MISSING_DEPENDENCIES := true
BUILD_BROKEN_DUP_RULES := true
BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES := true
# The AERA manifest strips 601 projects (remove-minimal.xml), so `required:`
# modules referenced by recovery's Android.bp are frequently absent. Without
# this, the product-module check turns those into a hard failure.
BUILD_BROKEN_MISSING_REQUIRED_MODULES := true
BUILD_BROKEN_PLUGIN_VALIDATION := soong-libaosprecovery_defaults soong-libguitwrp_defaults soong-libminuitwrp_defaults soong-vold_defaults

# ---------------------------------------------------------------------------
# Architecture
# ---------------------------------------------------------------------------
TARGET_ARCH := arm64
TARGET_ARCH_VARIANT := armv8-a
TARGET_CPU_ABI := arm64-v8a
TARGET_CPU_ABI2 :=
TARGET_CPU_VARIANT := generic
TARGET_CPU_VARIANT_RUNTIME := cortex-a75

TARGET_2ND_ARCH := arm
TARGET_2ND_ARCH_VARIANT := armv8-2a
TARGET_2ND_CPU_ABI := armeabi-v7a
TARGET_2ND_CPU_ABI2 := armeabi
TARGET_2ND_CPU_VARIANT := generic
TARGET_2ND_CPU_VARIANT_RUNTIME := cortex-a55

# ---------------------------------------------------------------------------
# Platform / bootloader
# ---------------------------------------------------------------------------
TARGET_BOARD_PLATFORM := mt6768
TARGET_BOOTLOADER_BOARD_NAME := mt6768
TARGET_NO_BOOTLOADER := true
TARGET_OTA_ASSERT_DEVICE := selene,selenes
TARGET_SCREEN_DENSITY := 440

# ---------------------------------------------------------------------------
# Kernel (prebuilt: dieD 4.19.325, the kernel selene actually runs)
#
# The stock MIUI 4.14 kernel cannot run this userspace: it has no
# CONFIG_WLAN_DRV_BUILD_IN and ships Mali r26p0 against r32p1 userspace, so the
# image it produced had neither WiFi nor GPU acceleration. dieD's 4.19 build has
# both, boots the stock system, and is what the verified images use.
#
# Addresses: mkbootimg writes kernel_addr = BASE + BOARD_KERNEL_OFFSET, and
# BOARD_KERNEL_OFFSET defaults to 0x8000. The dieD boot image's header says
# kernel 0x40080000, ramdisk 0x47c80000, tags 0x4bc80000, dtb 0x4bc80000, so
# the base is 0x40078000 and each offset carries the 0x8000. Setting BASE to
# 0x40080000 (the absolute kernel address) produced kernel_addr 0x40088000 --
# run 44142992180 shipped that and it cannot boot. Keep the arithmetic.
# ---------------------------------------------------------------------------
BOARD_BOOT_HEADER_VERSION := 2
# Kept for the TWRP/AERA boot-image tooling that still reads this name.
BOARD_BOOTIMG_HEADER_VERSION := 2
BOARD_KERNEL_BASE := 0x40078000
BOARD_KERNEL_CMDLINE := bootopt=64S3,32N2,64N2
BOARD_KERNEL_PAGESIZE := 2048
BOARD_RAMDISK_OFFSET := 0x07c08000
BOARD_KERNEL_TAGS_OFFSET := 0x0bc08000
# Not plumbed into BOARD_MKBOOTIMG_ARGS: this build never passes --dtb_offset,
# so mkbootimg keeps its own default (0x01f00000) and the header ends up with
# dtb_addr 0x41f78000 -- which is exactly what the stock 4.14 boot image has,
# and what the verified dual-boot image has. Left here for the tools that read
# the variable, but do not expect it to change the image.
BOARD_DTB_OFFSET := 0x0bc08000
BOARD_KERNEL_IMAGE_NAME := Image.gz
TARGET_PREBUILT_KERNEL := $(DEVICE_PATH)/prebuilt/Image.gz
TARGET_PREBUILT_DTB := $(DEVICE_PATH)/prebuilt/dtb.img
BOARD_PREBUILT_DTBOIMAGE := $(DEVICE_PATH)/prebuilt/dtbo.img
BOARD_INCLUDE_RECOVERY_DTBO := true
BOARD_MKBOOTIMG_ARGS += --header_version $(BOARD_BOOT_HEADER_VERSION)
BOARD_MKBOOTIMG_ARGS += --ramdisk_offset $(BOARD_RAMDISK_OFFSET)
BOARD_MKBOOTIMG_ARGS += --tags_offset $(BOARD_KERNEL_TAGS_OFFSET)
BOARD_MKBOOTIMG_ARGS += --dtb $(TARGET_PREBUILT_DTB)

# ---------------------------------------------------------------------------
# A/B + virtual A/B + dynamic partitions
# ---------------------------------------------------------------------------
AB_OTA_UPDATER := true
AB_OTA_PARTITIONS += \
    system \
    vendor \
    product \
    boot \
    vbmeta_vendor \
    vbmeta_system

# selene boots recovery from the boot partition; there is no recovery.img.
BOARD_USES_RECOVERY_AS_BOOT := true
TW_HAS_NO_RECOVERY_PARTITION := true

BOARD_USES_METADATA_PARTITION := true
BOARD_SUPPRESS_SECURE_ERASE := true

# PRODUCT_USE_DYNAMIC_PARTITIONS is a *product* variable and is marked
# readonly by product_config.mk before board_config.mk includes this file.
# Setting it here is a hard error on Android 16:
#   error: cannot assign to readonly variable: PRODUCT_USE_DYNAMIC_PARTITIONS
# It lives in device.mk instead; only the BOARD_* budget belongs here.
BOARD_SUPER_PARTITION_SIZE := 9126805504
BOARD_SUPER_PARTITION_GROUPS := xiaomi_dynamic_partitions
BOARD_XIAOMI_DYNAMIC_PARTITIONS_PARTITION_LIST := system vendor product
BOARD_XIAOMI_DYNAMIC_PARTITIONS_SIZE := 9122611200

# ---------------------------------------------------------------------------
# Partitions / filesystems
# ---------------------------------------------------------------------------
BOARD_BOOTIMAGE_PARTITION_SIZE := 67108864
BOARD_DTBOIMG_PARTITION_SIZE := 8388608
BOARD_FLASH_BLOCK_SIZE := 131072
BOARD_USERDATAIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_VENDORIMAGE_FILE_SYSTEM_TYPE := ext4
TARGET_COPY_OUT_VENDOR := vendor

TARGET_USERIMAGES_USE_EXT4 := true
TARGET_USERIMAGES_USE_F2FS := true
TARGET_USES_MKE2FS := true

# ---------------------------------------------------------------------------
# Verified boot
# ---------------------------------------------------------------------------
BOARD_AVB_ENABLE := true
BOARD_AVB_MAKE_VBMETA_IMAGE_ARGS += --flags 3
BOARD_AVB_VBMETA_SYSTEM := system product
BOARD_AVB_VBMETA_SYSTEM_KEY_PATH := external/avb/test/data/testkey_rsa2048.pem
BOARD_AVB_VBMETA_SYSTEM_ALGORITHM := SHA256_RSA2048
BOARD_AVB_VBMETA_SYSTEM_ROLLBACK_INDEX := $(PLATFORM_SECURITY_PATCH_TIMESTAMP)
BOARD_AVB_VBMETA_SYSTEM_ROLLBACK_INDEX_LOCATION := 1
BOARD_AVB_VBMETA_VENDOR := vendor
BOARD_AVB_VBMETA_VENDOR_KEY_PATH := external/avb/test/data/testkey_rsa2048.pem
BOARD_AVB_VBMETA_VENDOR_ALGORITHM := SHA256_RSA2048
BOARD_AVB_VBMETA_VENDOR_ROLLBACK_INDEX := $(PLATFORM_SECURITY_PATCH_TIMESTAMP)
BOARD_AVB_VBMETA_VENDOR_ROLLBACK_INDEX_LOCATION := 2

# Kept for parity with the PBRP selene tree. They are only consumed when a
# standalone recovery image is built; this device builds bootimage instead.
BOARD_AVB_RECOVERY_KEY_PATH := external/avb/test/data/testkey_rsa2048.pem
BOARD_AVB_RECOVERY_ALGORITHM := SHA256_RSA2048
BOARD_AVB_RECOVERY_ROLLBACK_INDEX := 1
BOARD_AVB_RECOVERY_ROLLBACK_INDEX_LOCATION := 1

# ---------------------------------------------------------------------------
# Recovery
# ---------------------------------------------------------------------------
TARGET_RECOVERY_FSTAB := $(DEVICE_PATH)/recovery/root/system/etc/recovery.fstab
TARGET_RECOVERY_PIXEL_FORMAT := RGBX_8888

# Keep the boot image small enough for the 64 MiB boot partition when an
# AnyKernel3 installer repacks the AERA ramdisk around a replacement kernel.
# The recovery tree's pack_ramdisk.py packs most of the runtime into
# aera-runtime.tar.xz and unpacks it from early-init with the static BusyBox,
# while the bootstrap closure (init, recovery, ADB, linker libraries) stays
# directly in the outer ramdisk. Measured on the published release ramdisk:
# 53,771,036 -> 43,869,695 bytes (-9,901,341 bytes / 9.44 MiB), leaving
# 8.62 MiB free with the tested 13.9 MB LittleSpammyMailman 4.19 AnyKernel3
# kernel and room for kernels up to ~21.75 MiB (4.19) / ~22.03 MiB (4.14).
# The outer ramdisk must stay gzip: the stock 4.14 kernel only has
# CONFIG_RD_GZIP, so the xz payload is unpacked by userspace, not the kernel.
AERA_USE_EXTREME_COMPRESSION := 1

# selene uses MediaTek metadata encryption + FBE v2 (keymaster 4.1 beanpod).
# The vendor fstab uses fileencryption=...:v2, so TWRP must use the v2
# fscrypt policy layout.
#
# Note the semantics: 1 selects v1, *anything else* selects the v2 path. So a
# value of 1 here would silently pick the wrong policy for this device.
AERA_INCLUDE_CRYPTO := true
AERA_INCLUDE_CRYPTO_FBE := true
AERA_INCLUDE_FBE_METADATA_DECRYPT := true
AERA_USE_FSCRYPT_POLICY := 2

# The vendor fstab.mt6768 is required for decryption, so do NOT set
# AERA_SKIP_ADDITIONAL_FSTAB on this device.

# The MTK keymaster/gatekeeper/boot HAL binaries in recovery/root are prebuilt,
# so the build system cannot discover their shared-library dependencies. List
# the modules here (so they are built) and relink the resulting .so files into
# the recovery ramdisk. The prebuilt keymaster 4.1 (beanpod) service needs the
# keymaster 4.0/4.1 interface libraries plus the support/portable libraries.
TARGET_RECOVERY_DEVICE_MODULES += \
    android.hardware.boot@1.0 \
    android.hardware.boot@1.1 \
    android.hardware.boot@1.2 \
    android.hardware.gatekeeper@1.0 \
    android.hardware.keymaster@4.0 \
    android.hardware.keymaster@4.1 \
    libkeymaster4 \
    libkeymaster41 \
    libkeymaster4support \
    libkeymaster4_1support \
    libkeymaster_messages \
    libkeymaster_portable \
    libpuresoftkeymasterdevice

AERA_RECOVERY_ADDITIONAL_RELINK_LIBRARY_FILES += \
    $(TARGET_OUT_SHARED_LIBRARIES)/android.hardware.boot@1.0.so \
    $(TARGET_OUT_SHARED_LIBRARIES)/android.hardware.boot@1.1.so \
    $(TARGET_OUT_SHARED_LIBRARIES)/android.hardware.boot@1.2.so \
    $(TARGET_OUT_SHARED_LIBRARIES)/android.hardware.keymaster@4.0.so \
    $(TARGET_OUT_SHARED_LIBRARIES)/android.hardware.keymaster@4.1.so \
    $(TARGET_OUT_SHARED_LIBRARIES)/libkeymaster4.so \
    $(TARGET_OUT_SHARED_LIBRARIES)/libkeymaster41.so \
    $(TARGET_OUT_SHARED_LIBRARIES)/libkeymaster4support.so \
    $(TARGET_OUT_SHARED_LIBRARIES)/libkeymaster4_1support.so \
    $(TARGET_OUT_SHARED_LIBRARIES)/libkeymaster_messages.so \
    $(TARGET_OUT_SHARED_LIBRARIES)/libkeymaster_portable.so \
    $(TARGET_OUT_SHARED_LIBRARIES)/libpuresoftkeymasterdevice.so

# Recovery tools
AERA_INCLUDE_FASTBOOTD := true
AERA_INCLUDE_LIBRESETPROP := true
AERA_INCLUDE_REPACKTOOLS := true
AERA_INCLUDE_RESETPROP := true

# Logging for bring-up
TARGET_USES_LOGD := true
AERA_INCLUDE_LOGCAT := true

# ---------------------------------------------------------------------------
# Display / input (1080x2400, 440 dpi, fbdev)
# ---------------------------------------------------------------------------
AERA_UI_ADAPTIVE_RESOLUTION := true
AERA_SCREEN_H := 2400
AERA_STATUS_H := 100
AERA_BRIGHTNESS_PATH := "/sys/class/leds/lcd-backlight/brightness"
AERA_DEFAULT_BRIGHTNESS := 600
AERA_FRAMERATE := 60
AERA_SCREEN_BLANK_ON_BOOT := true
AERA_THEME := portrait_hdpi
AERA_INPUT_BLACKLIST := "hbtp_vm"

# Redmi 10 vibration motor (MTK ODM vibrator node)
TW_LEDS_HAPTICS_DIR := /sys/devices/platform/odm/odm:vibrator@0/leds/vibrator

# ---------------------------------------------------------------------------
# Storage / USB
# ---------------------------------------------------------------------------
RECOVERY_SDCARD_ON_DATA := true
# Mount exFAT with the kernel driver, not exfat-fuse.
#
# AERA_INCLUDE_FUSE_EXFAT was a no-op: nothing in the AERA 16 recovery tree reads
# it. The real switch is TW_NO_EXFAT_FUSE (aera_config.mk maps AERA_NO_EXFAT_FUSE
# to it, and Android.mk turns it into -DTW_NO_EXFAT_FUSE).
#
# exfat-fuse is broken on this kernel. It mounts and lists directories, but
# every read returns nothing, so MTP copy from the card fails with Windows'
# 0x80040005 and any backup or zip install that reads the card silently gets
# zero bytes. On the device:
#
#   /sdcard1/Id.pdf            557373 bytes
#   head -c 64 /sdcard1/Id.pdf | wc -c   -> 33   (should be 64)
#   dd if=/sdcard1/Id.pdf bs=512 count=1 -> 0 bytes copied
#
# The dieD 4.19 kernel has CONFIG_EXFAT_FS built in (it is in /proc/filesystems),
# and mounting the same partition with -t exfat reads and writes correctly:
# 2257935 bytes at 12 MB/s, and a write/read round trip. With this flag
# partition.cpp skips the fuse mount and calls mount(2) with "exfat".
TW_NO_EXFAT_FUSE := true
AERA_INCLUDE_FUSE_NTFS := true
AERA_INCLUDE_NTFS_3G := true
TARGET_USE_CUSTOM_LUN_FILE_PATH := /config/usb_gadget/g1/functions/mass_storage.usb0/lun.%d/file

# ---------------------------------------------------------------------------
# Version metadata
# ---------------------------------------------------------------------------
PLATFORM_VERSION := 99.87.36
PLATFORM_VERSION_LAST_STABLE := $(PLATFORM_VERSION)
PLATFORM_SECURITY_PATCH := 2099-12-31
VENDOR_SECURITY_PATCH := $(PLATFORM_SECURITY_PATCH)
BOOT_SECURITY_PATCH := $(PLATFORM_SECURITY_PATCH)
AERA_DEVICE_VERSION := Redmi_10

# ---------------------------------------------------------------------------
# Device behaviour
# ---------------------------------------------------------------------------
TARGET_SYSTEM_PROP += $(DEVICE_PATH)/system.prop
AERA_EXCLUDE_APEX := true
AERA_EXCLUDE_DEFAULT_USB_INIT := true
AERA_DEFAULT_LANGUAGE := en
AERA_USE_TOOLBOX := true
