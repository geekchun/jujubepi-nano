# JujubePi Nano Mainline SDK

[![Platform][badge-platform]][dts]
[![Linux][badge-linux]][linux]
[![U-Boot][badge-uboot]][uboot]
[![BusyBox][badge-busybox]][busybox]
[![License][badge-license]][license]

---

## 目录

- [快速开始](#快速开始)
- [编译环境](#编译环境)
- [编译命令](#编译命令)
- [构建产物](#构建产物)
- [Flash 布局](#flash-布局)
- [自定义](#自定义)
- [License](#license)

---

## 组件版本

| 组件 | 版本 | 来源 |
|:--|:--|:--|
| Linux | 6.18 | [geekchun/linux][linux] 分支 `jujubepi-nano-v6.18` |
| U-Boot | 2026.01 | [geekchun/u-boot][uboot] 分支 `jujubepi-nano-v2026.01`（含 SPL） |
| BusyBox | 1.36.1 | 内置源码，静态链接 |
| RootFS | JFFS2 | 擦除块 64 KiB |
| Flash | 16 MiB | `winbond,w25q128jv` |

## 仓库结构

```
.
├── build.sh                    # 一键构建 / 打包
├── linux/                      # 内核（submodule）
│   └── arch/arm/boot/dts/allwinner/suniv-f1c100s-jujubepi-nano.dts
├── u-boot/                     # U-Boot（submodule）
├── thirdparty/
│   ├── busybox-1.36.1/         # BusyBox 源码
│   └── busybox-1.36.1.tar.bz2
└── out/                        # 构建产物（.gitignore 已忽略）
```

## 快速开始

### 1. 克隆仓库

```bash
git clone --recursive git@github.com:geekchun/jujubepi-nano.git
cd jujubepi-nano
```

`linux/` 与 `u-boot/` 是子模块，必须带 `--recursive`。已克隆但没拉子模块时补一条：

```bash
git submodule update --init --recursive
```

### 2. 安装依赖

Ubuntu / Debian：

```bash
sudo apt update
sudo apt install -y gcc-arm-linux-gnueabi build-essential bison flex bc \
  libssl-dev libelf-dev libncurses-dev \
  kmod cpio rsync python3 python3-dev \
  git wget curl xz-utils zip unzip file \
  mtd-utils
```

### 3. 编译

```bash
./build.sh
```

## 编译环境

### 系统版本

Ubuntu 22.04.3 LTS + gcc 11.4.0 + GNU Make 4.3 + bash 5.1 + mtd-utils 2.1.4。

### 工具链

F1C100s 为 **ARM926EJ-S，无 VFP**，必须使用 **soft-float** 前缀 `arm-linux-gnueabi-`，不能用 `arm-linux-gnueabihf-`。

`build.sh` 顶部：

```bash
TOOLCHAIN=/usr/bin                   # apt 安装位置，已在 PATH 外显式指定
CROSS=arm-linux-gnueabi-             # 内核 / U-Boot
BUSYBOX_CROSS=arm-linux-gnueabi-     # BusyBox
```

换用自备工具链时，只需把 `TOOLCHAIN` 指向它的 `bin/`，并保持 `CROSS` 前缀匹配。

## 编译命令

```bash
./build.sh [all|uboot|kernel|busybox|image|clean [all]]
```

| 命令 | 作用 |
|:--|:--|
| `./build.sh` / `all` | U-Boot → 内核 → BusyBox → 镜像，增量构建 |
| `./build.sh uboot` | 仅 U-Boot |
| `./build.sh kernel` | 仅内核 + DTB |
| `./build.sh busybox` | 仅 BusyBox，并安装 rootfs 树 |
| `./build.sh image` | 仅用 `out/bin` 现有产物打包 |
| `./build.sh clean` | 对三个工程各执行 `make clean`，保留 `.config` |
| `./build.sh clean all` | 删除整个 `out/` |

几点约定：

- 内核使用 out-of-tree 构建（`O=out/obj/kernel`），`.config` 仅在不存在时由 `jujubepi_nano_defconfig` 生成；要重新生成，删掉对应 `.config`
- 每个阶段以黄色 `===build xxx===` 开头，绿底 `===build successful===` 收尾并列出产物大小
- 完整日志写入 `out/obj/build-*.log`

## 构建产物

```
out/
├── obj/                  # 中间产物
│   ├── kernel/           # 内核构建树
│   ├── uboot/            # U-Boot 构建树
│   ├── busybox/          # BusyBox 构建树
│   └── build-*.log       # 各阶段完整日志
├── bin/                  # 可直接使用的编译产物
│   ├── u-boot-sunxi-with-spl.bin
│   ├── zImage
│   ├── suniv-f1c100s-jujubepi-nano.dtb
│   └── rootfs/           # BusyBox install 输出树
└── image/                # 打包产物
    ├── rootfs.jffs2
    └── jujubepi-nano-full.img
```

## Flash 布局

与 `linux/arch/arm/boot/dts/allwinner/suniv-f1c100s-jujubepi-nano.dts` 的 `fixed-partitions` 一致：

```
0x000000                                                          0x1000000
┌──────────┬────────┬────────────────────┬────────┬─────────────────────┐
│  u-boot  │  env   │      zImage        │  dtb   │   rootfs (JFFS2)    │
│   1 MiB  │ 256 KiB│      4.75 MiB      │ 256 KiB│      9.75 MiB       │
└──────────┴────────┴────────────────────┴────────┴─────────────────────┘
```

| 分区 | 偏移 | 大小 | 结束 |
|:--|:--|:--|:--|
| u-boot | `0x000000` | 1 MiB | `0x100000` |
| u-boot-env | `0x100000` | 256 KiB | `0x140000` |
| kernel | `0x140000` | 4.75 MiB | `0x600000` |
| dtb | `0x600000` | 256 KiB | `0x640000` |
| rootfs | `0x640000` | 9.75 MiB | `0x1000000` |

打包流程：

1. `mkfs.jffs2` 生成 `rootfs.jffs2`（擦除块 `0x10000`）
2. 生成 16 MiB、全 `0xFF` 的整片镜像
3. 按上表偏移依次 `dd` 写入 u-boot / zImage / dtb / rootfs
4. `truncate` 回 16 MiB，并校验各分区容量

## 自定义

| 需求 | 做法 |
|:--|:--|
| 改分区大小 | 同时改 DTS 的 `fixed-partitions` 与 `build.sh` 顶部的 `*_OFF` / `*_SIZE` / `IMG_SIZE`，二者必须一致 |
| 换内核配置 | 新增 `linux/arch/arm/configs/<name>_defconfig`，改 `DEFCONFIG`，删 `out/obj/kernel/.config` |
| 换 U-Boot 配置 | 改 `UBOOT_DEFCONFIG`，删 `out/obj/uboot/.config` |
| 动态链接 BusyBox | 改 `build_busybox()` 中把 `CONFIG_STATIC` 置 `y` 的 `sed` 逻辑 |

## License

[MIT][license] © 2026 geekchun

如果这个 SDK 对你有用，给个 ⭐ 吧。

[badge-platform]: https://img.shields.io/badge/platform-Allwinner%20F1C100s-orange?style=flat-square
[badge-linux]: https://img.shields.io/badge/linux-6.18-blue?style=flat-square
[badge-uboot]: https://img.shields.io/badge/u--boot-2026.01-green?style=flat-square
[badge-busybox]: https://img.shields.io/badge/busybox-1.36.1-yellow?style=flat-square
[badge-license]: https://img.shields.io/badge/license-MIT-brightgreen?style=flat-square

[dts]: linux/arch/arm/boot/dts/allwinner/suniv-f1c100s-jujubepi-nano.dts
[linux]: https://github.com/geekchun/linux
[uboot]: https://github.com/geekchun/u-boot
[busybox]: https://busybox.net
[license]: LICENSE