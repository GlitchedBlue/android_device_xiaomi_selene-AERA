# Copyright (C) 2026 AERA Recovery Project contributors
# SPDX-License-Identifier: Apache-2.0
#
# Product-side configuration for the Xiaomi Redmi 10 (selene).

DEVICE_PATH := device/xiaomi/selene

# ---------------------------------------------------------------------------
# Android 16 prebuilt validation
# ---------------------------------------------------------------------------
# The recovery ramdisk ships the stock MediaTek keymaster/gatekeeper/boot HAL
# binaries, which are built for 4 KiB pages. Android 16 otherwise rejects any
# prebuilt ELF that is not 16 KiB-page aligned.
PRODUCT_CHECK_PREBUILT_MAX_PAGE_SIZE := false

# ---------------------------------------------------------------------------
# A/B / virtual A/B
# ---------------------------------------------------------------------------
AB_OTA_POSTINSTALL_CONFIG += \
    RUN_POSTINSTALL_system=true \
    POSTINSTALL_PATH_system=system/bin/otapreopt_script \
    FILESYSTEM_TYPE_system=ext4 \
    POSTINSTALL_OPTIONAL_system=true

ENABLE_VIRTUAL_AB := true
$(call inherit-product, $(SRC_TARGET_DIR)/product/virtual_ab_ota.mk)

PRODUCT_USE_DYNAMIC_PARTITIONS := true

# ---------------------------------------------------------------------------
# API / VNDK level of the installed vendor image
# ---------------------------------------------------------------------------
PRODUCT_SHIPPING_API_LEVEL := 30
PRODUCT_TARGET_VNDK_VERSION := 31

# ---------------------------------------------------------------------------
# fastbootd
# ---------------------------------------------------------------------------
# AERA compiles fastbootd into the recovery binary through
# librecovery_fastboot when AERA_INCLUDE_FASTBOOTD is set. There is no
# separate `fastbootd` module in AERA 16, so do not add one to
# PRODUCT_PACKAGES here.

# ---------------------------------------------------------------------------
# Namespaces
# ---------------------------------------------------------------------------
PRODUCT_SOONG_NAMESPACES += \
    $(DEVICE_PATH)

# ---------------------------------------------------------------------------
# Boot-control HAL ABI shim
# ---------------------------------------------------------------------------
# recovery/root ships the Android 11 MediaTek boot HAL prebuilt, which imports
# android::base::Trim(std::string const&). Android 13 replaced that overload
# with a std::string_view one, so the prebuilt cannot be dlopen()ed on Android
# 16 and boot-hal-1-2 crash-loops while recovery waits forever in
# IBootControl::getService().
#
# libaera_boot_trim re-exports the missing symbol. The boot HAL's .rc override
# (recovery/root/system/etc/init/android.hardware.boot@1.2-service.rc) LD_PRELOADs
# it from /sbin, scoped to that one service. See bootctl_compat/trim_shim.cpp.
PRODUCT_PACKAGES += libaera_boot_trim

# ---------------------------------------------------------------------------
# Mali GPU backend (stock MediaTek graphics stack)
# ---------------------------------------------------------------------------
# apkreader's mali-testing backend reads these properties at runtime and loads
# the stock driver/HALs through a private linker namespace. The launch script
# (recovery/root/system/bin/selene-gpu-launch.sh) mounts the blob store on the
# `rescue` partition and links the stock libraries into /gpu/lib64;
# /system/bin/selene-gpu-test.sh is the manual probe.
#
# The properties name the real partitions directly. The staging script
# (recovery/root/system/bin/selene-gpu-launch.sh) runs at `on post-fs` and
# bind-mounts /vendor and /system_root to /gpu/stock-vendor and /gpu/stock-system.
# The Mali driver at /vendor/lib64/egl/libGLES_mali.so needs libraries from BOTH
# /vendor and /system (libui.so, libnativewindow.so, libgui.so, etc.), so both
# must be in the namespace's permitted paths. The gralloc1 shim
# (gralloc.mt6768.so) is NOT on the stock vendor; it comes from the blob store
# on the `rescue` partition and is staged into /gpu/lib64/hw/gralloc.mt6768.so.
#
# Verified against the stock V14.0.7.0.TKUMIXM vendor dump (Android 13):
#
#   vendor/lib64/egl/libGLES_mali.so                                  39 MB
#   vendor/lib64/hw/hwcomposer.mt6768.so                             HWC2
#   vendor/lib64/hw/gralloc.default.so     AOSP fbdev gralloc0 (HMI, no gralloc1)
#   vendor/lib64/hw/android.hardware.graphics.allocator@4.0-impl-mediatek.so
#   vendor/lib64/hw/android.hardware.graphics.mapper@4.0-impl-mediatek.so
#
# There is NO gralloc1 module anywhere on the device: gralloc.default.so is the
# generic fbdev gralloc0 module (fb_device_open + ashmem), and the MediaTek
# gralloc.mt6768.so that Android 10/11 trees shipped is gone. The backend calls
# gralloc1_open(), so ro.aera.gpu.gralloc names libaera_gralloc1, a shim that
# implements the gralloc1 API over the plain mali_gralloc entry points the
# MediaTek allocator@4.0 impl exports (gralloc1_compat/gralloc1_shim.cpp).
#
# Do not point it at gralloc.default.so: opening a gralloc0 device through
# gralloc1_open() hands the backend a mismatched function table.
#
# libaera_gralloc1 is not part of the ramdisk; CI publishes it as
# gralloc.mt6768.so and it is staged into the blob store like the other stock
# vendor libraries. PRODUCT_PACKAGES keeps it building with the image so the
# two never drift.
#
# The vendor paths below resolve because selene-gpu-setup.sh bind-mounts the
# real vendor partition (dm-6) over the ramdisk's empty /vendor directory at
# `on post-fs`. The ramdisk's /vendor is a stub; the real libraries only
# exist on the mapped logical partition.
PRODUCT_PACKAGES += libaera_gralloc1
PRODUCT_DEFAULT_PROPERTY_OVERRIDES += \
    ro.aera.gpu.mali_driver=/gpu/stock-vendor/lib64/egl/libGLES_mali.so \
    ro.aera.gpu.mali_libraries=/gpu/lib64:/gpu/stock-system/system/lib64:/gpu/stock-system/system/lib64/vndk-33:/gpu/stock-system/system/lib64/vndk-sp-33:/gpu/stock-system/system/lib64/vndk-32:/gpu/stock-system/system/lib64/vndk-sp-32:/vendor/lib64:/vendor/lib64/hw:/vendor/lib64/egl:/vendor/lib64/mt6768:/system/lib64 \
    ro.aera.gpu.gralloc=/gpu/lib64/hw/gralloc.mt6768.so \
    ro.aera.gpu.hwcomposer=/gpu/stock-vendor/lib64/hw/hwcomposer.mt6768.so \
    ro.aera.gpu.mali_permitted_paths=/gpu:/gpu-rescue:/vendor:/system \
    ro.aera.gpu.hwc_acquire_fence_ownership=composer

# MTK's composer keeps the acquire fence fd that setClientTarget() is given
# instead of dup()ing it: HWCMediator::displaySetClientTarget passes it straight
# to HWCBuffer::setAcquireFenceFd, which closes the *previous* fd and stores the
# new one. Closing it in MaliDisplay::Present() would therefore leave the
# composer holding a recycled fd number, so it must own the descriptor.
# ("caller" is mali_display.cpp's default, which is right for AOSP's composer.)

$(call inherit-product, $(DEVICE_PATH)/aera_selene.mk)
