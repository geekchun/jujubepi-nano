#!/bin/bash
# 一键编译/打包 jujubepi-nano
# 用法: ./build.sh [all|uboot|kernel|busybox|image|clean [all]]
#       clean        对 u-boot/kernel/busybox 各执行 make clean（保留 .config）
#       clean all    直接删除整个 out/
#
# out/obj    中间产物（u-boot / 内核 / busybox 构建树）
# out/bin    编译产物（u-boot-sunxi-with-spl.bin、zImage、dtb、rootfs 树）
# out/image  打包产物（rootfs.jffs2、整片镜像）

set -euo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
OUT="$ROOT/out"
OBJ="$OUT/obj"
BIN="$OUT/bin"
IMG="$OUT/image"

LINUX="$ROOT/linux"
UBOOT="$ROOT/u-boot"
BUSYBOX="$ROOT/thirdparty/busybox-1.36.1"

BUILD="$OBJ/kernel"
UBOOT_BUILD="$OBJ/uboot"
BUSYBOX_BUILD="$OBJ/busybox"
ROOTFS="$BIN/rootfs"

TOOLCHAIN=/usr/bin
CROSS=arm-linux-gnueabi-
BUSYBOX_CROSS=arm-linux-gnueabi-

DEFCONFIG=jujubepi_nano_defconfig
UBOOT_DEFCONFIG=jujubepi_nano_defconfig
KERNEL_IMAGE=zImage
UBOOT_BIN=u-boot-sunxi-with-spl.bin
DTB_FILE=suniv-f1c100s-jujubepi-nano.dtb

# 与 suniv-f1c100s-jujubepi-nano.dts 的 fixed-partitions 保持一致
UBOOT_OFF=0x0
UBOOT_SIZE=0x100000
KERNEL_OFF=0x140000
KERNEL_SIZE=0x4c0000
DTB_OFF=0x600000
DTB_SIZE=0x40000
ROOTFS_OFF=0x640000
ROOTFS_SIZE=0x9c0000
IMG_SIZE=0x1000000
ERASE_SIZE=0x10000

banner() { printf '\033[33m===build %s===\033[0m\n' "$1"; }
die()    { printf '\033[31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }
run() {
	local log=$1
	shift
	"$@" 2>&1 | tee "$log" || die "失败: $*"
}
fit() {
	local sz
	sz=$(stat -c%s "$1")
	[ "$sz" -le "$(( $2 ))" ] || die "$3 超出分区容量：$sz > $2"
}

report() {
	printf '\033[32m\nbuild successful!!!\033[0m\n'
	local f
	for f in "$BIN/$UBOOT_BIN" "$BIN/$KERNEL_IMAGE" "$BIN/$DTB_FILE" \
		"$IMG/rootfs.jffs2" "$IMG/jujubepi-nano-full.img"; do
		[ -f "$f" ] || continue
		awk -v n="${f#$ROOT/}" -v s="$(stat -c%s "$f")" \
			'BEGIN{printf "  %-46s %8.2f MB\n", n, s/1048576}'
	done

	printf '\n'
}

build_uboot() {
	mkdir -p "$OBJ" "$BIN"
	if [ ! -f "$UBOOT_BUILD/.config" ]; then
		banner "uboot config"
		run "$OBJ/build-uboot-config.log" make -C "$UBOOT" O="$UBOOT_BUILD" ARCH=arm \
			CROSS_COMPILE="$TOOLCHAIN/$CROSS" "$UBOOT_DEFCONFIG"
	fi

	banner "uboot"
	run "$OBJ/build-uboot.log" make -C "$UBOOT" O="$UBOOT_BUILD" ARCH=arm \
		CROSS_COMPILE="$TOOLCHAIN/$CROSS" -j"$(nproc)" all

	[ -f "$UBOOT_BUILD/$UBOOT_BIN" ] || die "未生成 $UBOOT_BIN"
	cp -f "$UBOOT_BUILD/$UBOOT_BIN" "$BIN/"
}

build_kernel() {
	mkdir -p "$OBJ" "$BIN"
	if [ ! -f "$BUILD/.config" ]; then
		banner "kernel config"
		[ -f "$LINUX/arch/arm/configs/$DEFCONFIG" ] || die "缺少 $DEFCONFIG"
		run "$OBJ/build-kernel-config.log" make -C "$LINUX" O="$BUILD" ARCH=arm \
			CROSS_COMPILE="$TOOLCHAIN/$CROSS" "$DEFCONFIG"
	fi

	banner "kernel"
	run "$OBJ/build-kernel.log" make -C "$LINUX" O="$BUILD" ARCH=arm \
		CROSS_COMPILE="$TOOLCHAIN/$CROSS" -j"$(nproc)" zImage dtbs

	[ -f "$BUILD/arch/arm/boot/$KERNEL_IMAGE" ] || die "未生成 $KERNEL_IMAGE"
	cp -f "$BUILD/arch/arm/boot/$KERNEL_IMAGE" "$BIN/"

	local dtb
	dtb=$(find "$BUILD/arch/arm/boot/dts" -name "$DTB_FILE" -print -quit 2>/dev/null || true)
	[ -n "$dtb" ] || dtb=$(find "$BUILD/arch/arm/boot/dts" -name '*.dtb' -print -quit 2>/dev/null || true)
	[ -n "$dtb" ] || die "未生成 dtb"
	cp -f "$dtb" "$BIN/"
}

build_busybox() {
	mkdir -p "$OBJ" "$BIN"
	if [ ! -d "$BUSYBOX_BUILD" ]; then
		cp -a "$BUSYBOX" "$BUSYBOX_BUILD"
		make -C "$BUSYBOX_BUILD" clean >/dev/null 2>&1 || true
	fi
	if [ ! -f "$BUSYBOX_BUILD/.config" ]; then
		banner "busybox config"
		run "$OBJ/build-busybox-config.log" make -C "$BUSYBOX_BUILD" ARCH=arm \
			CROSS_COMPILE="$BUSYBOX_CROSS" defconfig
		sed -i 's/^# CONFIG_STATIC is not set/CONFIG_STATIC=y/' "$BUSYBOX_BUILD/.config"
		grep -q '^CONFIG_STATIC=y' "$BUSYBOX_BUILD/.config" \
			|| echo 'CONFIG_STATIC=y' >> "$BUSYBOX_BUILD/.config"
	fi

	banner "busybox"
	run "$OBJ/build-busybox.log" make -C "$BUSYBOX_BUILD" ARCH=arm \
		CROSS_COMPILE="$BUSYBOX_CROSS" -j"$(nproc)"

	banner "rootfs"
	run "$OBJ/build-rootfs.log" make -C "$BUSYBOX_BUILD" ARCH=arm \
		CROSS_COMPILE="$BUSYBOX_CROSS" CONFIG_PREFIX="$ROOTFS" install

	mkdir -p "$ROOTFS/dev" "$ROOTFS/proc" "$ROOTFS/sys" "$ROOTFS/tmp" "$ROOTFS/root" "$ROOTFS/etc/init.d"
	cat > "$ROOTFS/etc/inittab" <<'EOF'
::sysinit:/etc/init.d/rcS
::askfirst:/bin/sh
::ctrlaltdel:/sbin/reboot
EOF
	cat > "$ROOTFS/etc/passwd" <<'EOF'
root::0:0:root:/root:/bin/sh
EOF
	cat > "$ROOTFS/etc/group" <<'EOF'
root:x:0:
EOF
	cat > "$ROOTFS/etc/profile" <<'EOF'
export HOME=/root
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PS1='\h:\w \$ '
EOF
	cat > "$ROOTFS/etc/init.d/rcS" <<'EOF'
#!/bin/sh
mount -t proc none /proc
mount -t sysfs none /sys
mount -t tmpfs none /tmp
hostname jujubepi-nano
export HOME=/root
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PS1='\h:\w \$ '
cd /root
exec /bin/sh
EOF
	chmod +x "$ROOTFS/etc/init.d/rcS"
}

pack_image() {
	banner "image"
	mkdir -p "$IMG"

	local ub="$BIN/$UBOOT_BIN" k="$BIN/$KERNEL_IMAGE" d="$BIN/$DTB_FILE"
	local r="$IMG/rootfs.jffs2" full="$IMG/jujubepi-nano-full.img"

	[ -f "$ub" ] || die "缺少 $ub"
	[ -f "$k" ] || die "缺少 $k"
	[ -f "$d" ] || die "缺少 $d"
	[ -f "$ROOTFS/bin/busybox" ] || die "缺少 $ROOTFS，先跑 ./build.sh busybox"

	fit "$ub" "$UBOOT_SIZE" u-boot
	fit "$k" "$KERNEL_SIZE" zImage
	fit "$d" "$DTB_SIZE" dtb

	run "$OBJ/build-jffs2.log" mkfs.jffs2 -d "$ROOTFS" -o "$r" \
		-e "$ERASE_SIZE" -n
	fit "$r" "$ROOTFS_SIZE" rootfs.jffs2

	head -c "$(( IMG_SIZE ))" /dev/zero | tr '\0' '\377' > "$full"
	dd if="$ub" of="$full" bs=4096 seek=$((UBOOT_OFF / 4096)) conv=notrunc status=none
	dd if="$k" of="$full" bs=4096 seek=$((KERNEL_OFF / 4096)) conv=notrunc status=none
	dd if="$d" of="$full" bs=4096 seek=$((DTB_OFF / 4096)) conv=notrunc status=none
	dd if="$r" of="$full" bs=4096 seek=$((ROOTFS_OFF / 4096)) conv=notrunc status=none
	truncate -s "$(( IMG_SIZE ))" "$full"
}

clean_builds() {
	banner "clean"
	mkdir -p "$OBJ"
	if [ -d "$UBOOT_BUILD" ]; then
		run "$OBJ/build-clean-uboot.log" make -C "$UBOOT" O="$UBOOT_BUILD" ARCH=arm \
			CROSS_COMPILE="$TOOLCHAIN/$CROSS" clean
	fi
	if [ -d "$BUILD" ]; then
		run "$OBJ/build-clean-kernel.log" make -C "$LINUX" O="$BUILD" ARCH=arm \
			CROSS_COMPILE="$TOOLCHAIN/$CROSS" clean
	fi
	if [ -d "$BUSYBOX_BUILD" ]; then
		run "$OBJ/build-clean-busybox.log" make -C "$BUSYBOX_BUILD" ARCH=arm \
			CROSS_COMPILE="$BUSYBOX_CROSS" clean
	fi
	printf '\033[32m===clean done===\033[0m\n'
}

MODE=${1:-all}
case "$MODE" in
	all)     build_uboot; build_kernel; build_busybox; pack_image; report ;;
	uboot)   build_uboot; report ;;
	kernel)  build_kernel; report ;;
	busybox) build_busybox; report ;;
	image)   pack_image; report ;;
	clean)
		if [ "${2:-}" = "all" ]; then
			banner "clean all"
			rm -rf "$OUT"
			printf '\033[32m===clean done===\033[0m\n'
		else
			clean_builds
		fi
		;;
	*)       die "未知模式: $MODE（可用 all uboot kernel busybox image clean [all]）" ;;
esac

printf '\033[32m===build time %ds===\033[0m\n' "$SECONDS"
