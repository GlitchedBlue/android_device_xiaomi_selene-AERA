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
# (recovery/root/system/bin/selene-gpu-launch.sh) loop-mounts the ROM's own
# vendor<slot> and system<slot> extents out of `super` read-only at
# /gpu/stock-vendor and /gpu/stock-system, then links their libraries into
# /gpu/lib64. No rescue partition or blob store is needed. The old rescue blob
# store is only a fallback when super cannot be parsed or mounted, so an
# already provisioned device keeps working. /system/bin/selene-gpu-test.sh is
# the manual probe.
#
# The properties name the loop mounts in place, with no bind mount. Two
# reasons: bionic checks the *realpath* of every library against the
# namespace's permitted paths (so a link that leaves them is refused even when
# the path it was opened by is allowed), and a bind mount has to be visible in
# the mount namespace of the process that loads the driver, which init's boot
# actions do not guarantee for the recovery service. A real path on a real
# mount has neither problem.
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
# libaera_gralloc1 is built by CI and copied into the recovery root at
# /sbin/gralloc.mt6768.so, so it ships inside the boot image ramdisk;
# selene-gpu-libraries.sh copies it to /gpu/lib64/hw where the backend opens
# it. CI still publishes gralloc.mt6768.so as a release asset for manual blob
# store updates. PRODUCT_PACKAGES keeps it building with the image so the two
# never drift.
PRODUCT_PACKAGES += libaera_gralloc1
PRODUCT_DEFAULT_PROPERTY_OVERRIDES += \
    ro.aera.gpu.mali_driver=/gpu/stock-vendor/lib64/egl/libGLES_mali.so \
    ro.aera.gpu.mali_libraries=/gpu/lib64 \
    ro.aera.gpu.gralloc=/gpu/lib64/hw/gralloc.mt6768.so \
    ro.aera.gpu.hwcomposer=/gpu/stock-vendor/lib64/hw/hwcomposer.mt6768.so \
    ro.aera.gpu.mali_permitted_paths=/gpu:/gpu/stock-vendor:/gpu/stock-system:/gpu-rescue:/vendor \
    ro.aera.gpu.hwc_acquire_fence_ownership=composer

# ---------------------------------------------------------------------------
# Browser Mali backend (offscreen EGL bridge)
# ---------------------------------------------------------------------------
# The browser jail uses the same phone's Mali driver through a flat, root-owned
# directory of real library files (/gpu/browser-lib64), staged at boot by
# selene-gpu-libraries.sh from the mounted ROM's graphics closure. The signed
# browser runtime is musl-based; CI builds apkreader's pinned offscreen EGL
# bridge into the ramdisk at /sbin/aera-browser-mali. The jail validates every
# directory component and library file before bind-mounting them, so no
# symlinks or subdirectories may appear under /gpu/browser-lib64.
#
# android_sdk is the API level libhybris uses for its Android 13 compatibility
# hooks; the selene vendor blobs are Android 13 (SDK 33), and the jail accepts
# 21..35.
PRODUCT_DEFAULT_PROPERTY_OVERRIDES += \
    ro.aera.browser.mali_libraries=/gpu/browser-lib64 \
    ro.aera.browser.android_sdk=33 \
    ro.aera.browser.mali_bridge=/sbin/aera-browser-mali

# MTK's composer keeps the acquire fence fd that setClientTarget() is given
# instead of dup()ing it: HWCMediator::displaySetClientTarget passes it straight
# to HWCBuffer::setAcquireFenceFd, which closes the *previous* fd and stores the
# new one. Closing it in MaliDisplay::Present() would therefore leave the
# composer holding a recycled fd number, so it must own the descriptor.
# ("caller" is mali_display.cpp's default, which is right for AOSP's composer.)

$(call inherit-product, $(DEVICE_PATH)/aera_selene.mk)
