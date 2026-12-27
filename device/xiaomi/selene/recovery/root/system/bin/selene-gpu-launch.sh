#!/system/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# Stage selene's Mali graphics stack before AERA starts.
#
# The stack is taken from the phone's own ROM: `vendor` and `system` are
# logical partitions inside `super`. AERA maps them in-process only after the
# recovery service has already initialised its GPU, so this script maps the
# two partitions itself, before init starts recovery.
#
# How: parse the Android sparse/LP metadata at the head of `/dev/block/by-name/
# super`, find the linear extent of `vendor<slot>` and `system<slot>`, and put
# a read-only loop device over each extent with `losetup -o OFFSET -S SIZE -r`.
# The kernel loop worker reads the underlying block device in the `kernel`
# domain, which the shipped recovery policy denies while SELinux is enforcing
# even though recovery itself may read `super`; the script therefore switches
# SELinux to Permissive first. That is also what lets the mounted loop files
# stay readable for the whole recovery session. Loop-mounting is read-only:
# nothing on the real partitions is modified.
#
# Mount layout:
#
#   /gpu/stock-vendor/lib64/{*.so, egl/*.so, hw/*.so}   loop mount of vendor<slot>
#   /gpu/stock-system/system/lib64/*.so                loop mount of system<slot>
#
# `ro.aera.gpu.mali_driver` and `hwcomposer` name /gpu/stock-vendor directly;
# /gpu/lib64 holds soname symlinks and the embedded gralloc1 shim (staged by
# selene-gpu-libraries.sh). There is deliberately no bind mount: bionic checks
# the realpath of every driver-namespace library against
# ro.aera.gpu.mali_permitted_paths, and a real loop mount is a real path.
#
# If super cannot be parsed or the ROM stack cannot be mounted, the old rescue
# blob store (/gpu-rescue/aera-gpu) is used as a fallback so an already
# provisioned device keeps its working GPU path. Rescue is mounted ONLY in
# that fallback branch: on the boot-only path this script never touches the
# rescue partition, so a device with nothing but this boot image flashed has
# zero /gpu-rescue mounts and zero /gpu-rescue library mappings.
#
# This script runs from `on post-fs` in init.recovery.mt6768.rc, before init
# starts any service class, and `exec` makes init wait for it. It must NOT exec
# /system/bin/recovery: init starts the recovery service itself.

export PATH=/system/bin:/sbin:/vendor/bin
LOG=/tmp/aera-gpu-boot.log
: > "$LOG"

log() { echo "$*" >> "$LOG"; }

SUPER=/dev/block/by-name/super
RESCUE=/dev/block/by-name/rescue
BLOB=/gpu-rescue/aera-gpu
VENDOR_MOUNT=/gpu/stock-vendor
SYSTEM_MOUNT=/gpu/stock-system

V_OFF=
V_SIZE=
S_OFF=
S_SIZE=
P_OFF=
P_SIZE=
LOOP=
V_LOOP=
S_LOOP=

read_u32() {
    od -An -tu4 -j "$2" -N 4 "$1" 2>/dev/null | tr -d ' \r\n'
}

slot_suffix() {
    suffix=$(getprop ro.boot.slot_suffix 2>/dev/null)
    if [ -z "$suffix" ]; then
        suffix=$(tr ' ' '\n' < /proc/cmdline 2>/dev/null |
            sed -n 's/^androidboot.slot_suffix=//p' | head -n 1)
    fi
    [ -n "$suffix" ] || suffix=_a
    echo "$suffix"
}

# Parse one LP partition table loaded in /tmp/lp_meta.bin and set P_OFF/P_SIZE
# from its single linear extent. P_OFF/P_SIZE are byte offsets on `super`
# (LP extents are counted in 512-byte sectors).
find_partition() {
    mf=$1
    want=$2
    hsz=$(read_u32 "$mf" 8)
    p_off=$(read_u32 "$mf" 80)
    p_num=$(read_u32 "$mf" 84)
    p_esz=$(read_u32 "$mf" 88)
    e_off=$(read_u32 "$mf" 92)
    e_esz=$(read_u32 "$mf" 100)
    case "$hsz:$p_off:$p_num:$p_esz:$e_off:$e_esz" in
        *[!0-9:]*|:*) return 1 ;;
    esac
    [ "$p_num" -gt 0 ] && [ "$p_esz" -gt 0 ] && [ "$e_esz" -gt 0 ] || return 1
    i=0
    while [ "$i" -lt "$p_num" ]; do
        pos=$((hsz + p_off + i * p_esz))
        nm=$(dd if="$mf" bs=1 skip="$pos" count="${#want}" 2>/dev/null)
        if [ "$nm" = "$want" ]; then
            first=$(read_u32 "$mf" $((pos + 40)))
            count=$(read_u32 "$mf" $((pos + 44)))
            case "$first:$count" in *[!0-9:]*|:*) return 1 ;; esac
            [ "$count" -eq 1 ] || return 1
            ex=$((hsz + e_off + first * e_esz))
            nsec=$(read_u32 "$mf" "$ex")
            ttype=$(read_u32 "$mf" $((ex + 8)))
            tsector=$(read_u32 "$mf" $((ex + 12)))
            case "$nsec:$ttype:$tsector" in *[!0-9:]*|:*) return 1 ;; esac
            [ "$ttype" -eq 0 ] && [ "$nsec" -gt 0 ] && [ "$tsector" -gt 0 ] || return 1
            # Shell arithmetic is 32-bit and a byte offset can exceed 2 GiB
            # (vendor_a sits past 3.4 GB on selene); let awk do the maths.
            P_OFF=$(awk "BEGIN { printf \"%.0f\", $tsector * 512 }")
            P_SIZE=$(awk "BEGIN { printf \"%.0f\", $nsec * 512 }")
            return 0
        fi
        i=$((i + 1))
    done
    return 1
}

load_meta() {
    ms=$1
    moff=$((12288 + ms * meta_max))
    [ $((moff % 4096)) -eq 0 ] || return 1
    dd if="$SUPER" of=/tmp/lp_meta.bin bs=4096 skip=$((moff / 4096)) \
        count=$((meta_max_blocks + 1)) 2>/dev/null
    [ "$(read_u32 /tmp/lp_meta.bin 0)" = "1095520304" ]   # 0x414c5030
}

# Find vendor<slot> and system<slot>. The primary metadata slot for a slot
# suffix is 0 for _a and 1 for _b; fall back to the other populated slot in
# case only one table was written.
parse_super() {
    slot=$1
    [ -e "$SUPER" ] || return 1
    [ "$(read_u32 "$SUPER" 4096)" = "1634485351" ] || return 1   # 0x616c4467
    meta_max=$(read_u32 "$SUPER" 4136)
    slot_count=$(read_u32 "$SUPER" 4140)
    case "$meta_max:$slot_count" in *[!0-9:]*|:*) return 1 ;; esac
    [ "$meta_max" -gt 0 ] && [ "$slot_count" -gt 0 ] || return 1
    case "$slot" in
        _b) primary=1 ;;
        _c) primary=2 ;;
        *) primary=0 ;;
    esac
    [ "$primary" -lt "$slot_count" ] || primary=0
    meta_max_blocks=$((meta_max / 4096))
    [ "$meta_max_blocks" -gt 0 ] || meta_max_blocks=1

    ms=$primary
    tries=0
    while [ "$tries" -lt 2 ]; do
        if load_meta "$ms"; then
            if find_partition /tmp/lp_meta.bin "vendor$slot"; then
                V_OFF=$P_OFF
                V_SIZE=$P_SIZE
                if find_partition /tmp/lp_meta.bin "system$slot"; then
                    S_OFF=$P_OFF
                    S_SIZE=$P_SIZE
                    return 0
                fi
            fi
        fi
        [ "$slot_count" -gt 1 ] || break
        [ "$tries" -eq 0 ] && ms=$((1 - primary))
        tries=$((tries + 1))
    done
    return 1
}

find_loop() {
    n=0
    while [ "$n" -lt 16 ]; do
        lp=/dev/block/loop$n
        if [ -e "$lp" ] && [ ! -e "/sys/block/loop$n/loop/backing_file" ]; then
            LOOP=$lp
            return 0
        fi
        n=$((n + 1))
    done
    return 1
}

mount_loop() {
    off=$1
    size=$2
    target=$3
    [ -n "$off" ] && [ "$off" != 0 ] && [ -n "$size" ] && [ "$size" != 0 ] || return 1
    find_loop || { log "no free loop device for $target"; return 1; }
    if ! losetup -o "$off" -S "$size" -r "$LOOP" "$SUPER" >>"$LOG" 2>&1; then
        log "losetup failed for $target at $off+$size"
        return 1
    fi
    mkdir -p "$target"
    for fs in ext4 erofs; do
        if mount -t "$fs" -o ro "$LOOP" "$target" >>"$LOG" 2>&1; then
            log "mounted $target from $LOOP ($fs, offset $off, size $size)"
            return 0
        fi
    done
    losetup -d "$LOOP" >>"$LOG" 2>&1
    log "mount failed for $target on $LOOP"
    return 1
}

mkdir -p /gpu

# NOTE: rescue is deliberately NOT mounted here. The boot-only path below
# stages everything from the ROM inside `super`; rescue is mounted only in
# the fallback branch after the ROM path has failed.

slot=$(slot_suffix)
log "slot suffix: $slot"

old_enforce=$(getenforce 2>/dev/null)
setenforce 0 2>>"$LOG"
log "SELinux: $old_enforce -> $(getenforce 2>/dev/null) (loop mounts need Permissive)"

rom_ok=0
rom_vendor=0
rom_system=0
if parse_super "$slot"; then
    log "super LP $slot: vendor off=$V_OFF size=$V_SIZE; system off=$S_OFF size=$S_SIZE"
    if mount_loop "$V_OFF" "$V_SIZE" "$VENDOR_MOUNT"; then
        rom_vendor=1
        V_LOOP=$LOOP
    fi
    if mount_loop "$S_OFF" "$S_SIZE" "$SYSTEM_MOUNT"; then
        rom_system=1
        S_LOOP=$LOOP
    fi
    if [ "$rom_vendor" = 1 ] && [ "$rom_system" = 1 ] &&
        [ -f "$VENDOR_MOUNT/lib64/egl/libGLES_mali.so" ] &&
        [ -f "$SYSTEM_MOUNT/system/lib64/libnativewindow.so" ]; then
        rom_ok=1
    fi
else
    log "could not read vendor$slot/system$slot from super LP metadata"
fi

if [ "$rom_ok" = 1 ]; then
    log "using ROM vendor ($VENDOR_MOUNT) and ROM system ($SYSTEM_MOUNT/system)"
    if AERA_GPU_VENDOR="$VENDOR_MOUNT" AERA_GPU_SYSTEM="$SYSTEM_MOUNT/system" \
        sh /system/bin/selene-gpu-libraries.sh >>"$LOG" 2>&1; then
        log "staged: $(ls /gpu/lib64 2>/dev/null | wc -l) libraries in /gpu/lib64"
    else
        log "library staging failed"
    fi
else
    # ROM path failed. Only now touch rescue, as a fallback for devices that
    # were provisioned with the old blob store. A clean boot-only device
    # never reaches the mount below.
    if [ -e "$RESCUE" ] && ! grep -qs " /gpu-rescue " /proc/mounts; then
        mkdir -p /gpu-rescue
        if mount -o ro "$RESCUE" /gpu-rescue 2>/dev/null; then
            log "mounted rescue -> /gpu-rescue (fallback)"
        else
            log "could not mount rescue"
        fi
    fi
    if [ -f "$BLOB/vendor/lib64/egl/libGLES_mali.so" ]; then
    log "ROM stack unavailable; falling back to rescue blob store at $BLOB"
    if [ "$rom_vendor" = 1 ]; then
        umount "$VENDOR_MOUNT" 2>/dev/null
        [ -n "$V_LOOP" ] && losetup -d "$V_LOOP" >>"$LOG" 2>&1
    fi
    if [ "$rom_system" = 1 ]; then
        umount "$SYSTEM_MOUNT" 2>/dev/null
        [ -n "$S_LOOP" ] && losetup -d "$S_LOOP" >>"$LOG" 2>&1
    fi
    # The build-time properties name $VENDOR_MOUNT; point it at the blob
    # vendor tree (realpath stays under /gpu-rescue, which is permitted).
    if [ -d "$VENDOR_MOUNT" ] && [ ! -L "$VENDOR_MOUNT" ] &&
        [ -z "$(ls -A "$VENDOR_MOUNT" 2>/dev/null)" ]; then
        rmdir "$VENDOR_MOUNT" 2>/dev/null
    fi
    [ -e "$VENDOR_MOUNT" ] || ln -s "$BLOB/vendor" "$VENDOR_MOUNT" 2>>"$LOG"
    if AERA_GPU_VENDOR="$BLOB/vendor" AERA_GPU_SYSTEM="$BLOB/system" \
        sh /system/bin/selene-gpu-libraries.sh >>"$LOG" 2>&1; then
        log "staged from blob store: $(ls /gpu/lib64 2>/dev/null | wc -l) libraries in /gpu/lib64"
    else
        log "blob library staging failed"
    fi
    else
        log "no ROM vendor mount and no blob store at $BLOB; GPU backend will fall back to software"
    fi
fi

log "done"
