#!/bin/bash
# ==============================================================================
# EXTREME++ BMW Edition Kernel Build Script
# Maintainer: PandeyJI-9
# Device: POCO F4 (munch) | Targets: HyperOS 4 / HyperOS & AOSP (Android 13–17)
# ==============================================================================

set -e
trap 'echo "❌ [ERROR] Script failed on line $LINENO"; exit 1' ERR

if [ -z "$1" ]; then
    echo "[!] Error: No device specified."
    echo "Usage: $0 <device_name> [ksu_susfs|ksu_no_susfs|noroot|finasu|both|all] [hyperos|aosp|both]"
    exit 1
fi

DEVICE_NAME="$1"
DEFCONFIG="${DEVICE_NAME}_defconfig"

ROOT_MODE="${2:-ksu_susfs}"
ROOT_MODE=$(echo "$ROOT_MODE" | tr '[:upper:]' '[:lower:]')
case "$ROOT_MODE" in
    ksu_susfs|susfs|root|ksu|true|1)
        ROOT_MODE="ksu_susfs"
        ;;
    ksu_no_susfs|nosusfs|no_susfs|ksunosusfs)
        ROOT_MODE="ksu_no_susfs"
        ;;
    noroot|clean|false|0)
        ROOT_MODE="noroot"
        ;;
    all)
        ROOT_MODE="all"
        ;;
    both)
        ROOT_MODE="both"
        ;;
    finasu)
        ROOT_MODE="finasu"
        ;;
    *)
        ROOT_MODE="ksu_susfs"
        ;;
esac

TARGET_OS="${3:-both}"
TARGET_OS=$(echo "$TARGET_OS" | tr '[:upper:]' '[:lower:]')
case "$TARGET_OS" in
    hyperos|miui) TARGET_OS="hyperos" ;;
    aosp) TARGET_OS="aosp" ;;
    *) TARGET_OS="both" ;;
esac

KERNEL_DIR="$(pwd)"
TOOLCHAIN_BIN="$HOME/zyc-clang/bin"

export PATH="${TOOLCHAIN_BIN}:${PATH}"
export ARCH="arm64"
export SUBARCH="arm64"
export CROSS_COMPILE="aarch64-linux-gnu-"
export CROSS_COMPILE_ARM32="arm-linux-gnueabi-"
export CCACHE_DIR="$HOME/.cache/ccache_mikernel"
export CCACHE_EXEC=$(command -v ccache)
export USE_CCACHE=1

# Kernel version-string identity: "Linux version ... (notswitcherx@ExtremePlus) ..."
export KBUILD_BUILD_USER="notswitcherx"
export KBUILD_BUILD_HOST="ExtremePlus"

TOTAL_CORES=$(nproc --all)
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "🚀 EXTREME++ BMW Edition Build Engine Initiated!"
echo "   Device: POCO F4 (munch / SM8250-AC)"
echo "   Root Mode: ${ROOT_MODE}"
echo "   Target Mode: ${TARGET_OS}"
echo "   System Cores: ${TOTAL_CORES} (Running at Full Speed)"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

# ------------------------------------------
# 1. Base Cleanup & Custom Defconfig Tunables
# ------------------------------------------
echo "[*] Cleaning previous temporary outputs..."
rm -rf out out_hyperos out_aosp anykernel anykernel_* EXTREME++*.zip
find . -type f \( -name "dtbo.img" -o -name "Image" -o -name "Image.gz" \) -delete

# EXTREME+ Governor & GPU Devfreq base symbols.
# ZRAM/swap stay at the stock AstideLabs configuration (LZ4 default).
cat >> "arch/arm64/configs/${DEFCONFIG}" << 'EOF'
CONFIG_PM_DEVFREQ=y
CONFIG_DEVFREQ_GOV_QCOM_ADRENO_TZ=y
CONFIG_DEVFREQ_GOV_QCOM_GPUBW_MON=y
CONFIG_QCOM_ADRENO_DEFAULT_GOVERNOR="msm-adreno-tz"
CONFIG_QCOM_KGSL=y
CONFIG_CPU_FREQ_GOV_EXTREME_PLUS=y
CONFIG_CPU_FREQ_GOV_SCHEDUTIL=y
CONFIG_CPU_FREQ_DEFAULT_GOV_EXTREME_PLUS=y
CONFIG_CPU_FREQ_DEFAULT_GOV="extreme+"
CONFIG_TCP_CONG_BBR=y
CONFIG_DEFAULT_BBR=y
CONFIG_DEFAULT_TCP_CONG="bbr"
CONFIG_NET_SCH_FQ=y
CONFIG_NET_SCH_FQ_CODEL=y
EOF

# ------------------------------------------
# 3. KernelSU (RKSU / ReSukiSU Multi-Manager Non-GKI 4.19 with SuSFS v2.3.0) Setup Function
# ------------------------------------------
inject_ksu_susfs() {
    if [ -d "KernelSU" ] || [ -d "drivers/kernelsu" ]; then
        echo "[*] ReSukiSU source already present, skipping re-injection..."
        prepare_finasu_cert
        return 0
    fi
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "⚡ Injecting ReSukiSU / KowSU Multi-Manager & SuSFS v2.3.0 Source..."
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    # ReSukiSU main setup.sh now clones Baka-SU/BakaSU after the project rename, and tag
    # v4.2.0-rc3 was removed, causing fallback to incompatible BakaSU main (needs newer SUSFS).
    # Pin the pre-rename setup.sh and exact v4.2.0-rc3 commit (compatible with SUSFS v2.3.0).
    local RESUKISU_COMMIT="239e1e8871b8fcd51a6e5b3002e0ba522fdd99fb"
    local RESUKISU_SETUP_COMMIT="6930e97b59f8f5a7a2e75583f7be1cf982856157"
    curl -LSs --fail "https://raw.githubusercontent.com/ReSukiSU/ReSukiSU/${RESUKISU_SETUP_COMMIT}/kernel/setup.sh" -o ksu_setup_pinned.sh || true
    if [ -s ksu_setup_pinned.sh ]; then
        bash ksu_setup_pinned.sh "${RESUKISU_COMMIT}" || echo "[!] Pinned setup.sh exited non-zero; verifying KernelSU checkout directly..."
    fi
    rm -f ksu_setup_pinned.sh
    if [ -d "KernelSU/.git" ]; then
        git -C KernelSU checkout "${RESUKISU_COMMIT}" || { echo "❌ [ERROR] Failed to checkout pinned ReSukiSU commit ${RESUKISU_COMMIT}"; exit 1; }
    fi
    if [ ! -f "drivers/kernelsu/Kconfig" ]; then
        echo "❌ [ERROR] ReSukiSU/KowSU injection failed: drivers/kernelsu/Kconfig not found."
        exit 1
    fi

    if [ -f "drivers/kernelsu/Kconfig" ]; then
        sed -i 's/default KSU_TRACEPOINT_HOOK/default KSU_SUSFS/' drivers/kernelsu/Kconfig
        echo "[+] Default hook set to KSU_SUSFS in drivers/kernelsu/Kconfig"
    fi

    python3 -c '
import os

candidates = [
    "drivers/kernelsu/kernel/manager/apk_sign.c",
    "drivers/kernelsu/manager/apk_sign.c",
    "drivers/kernelsu/apk_sign.c",
]
apk_sign_path = next((p for p in candidates if os.path.exists(p)), None)
if apk_sign_path:
    with open(apk_sign_path, "r") as f:
        content = f.read()

    hook_target = "return check_v2_signature(path, signature_index);"
    hook_replacement = """// Bulletproof Fallback: check known manager package names
    if (check_v2_signature(path, signature_index))
        return true;
    char pkg_buf[128];
    if (get_pkg_from_apk_path(pkg_buf, path) == 0) {
        if (!strcmp(pkg_buf, "me.weishu.kernelsu") ||
            !strcmp(pkg_buf, "org.resukisu.resukisu") ||
            !strcmp(pkg_buf, "org.bakasu.bakasu") ||
            !strcmp(pkg_buf, "com.sukisu.ultra") ||
            !strcmp(pkg_buf, "com.kowx712.supermanager") ||
            !strcmp(pkg_buf, "me.yuki.fina") ||
            !strcmp(pkg_buf, "me.yuki.fina.pr") ||
            !strcmp(pkg_buf, "com.resukisu")) {
            pr_info("PROJECT EXTREME+: Manager recognized by known package name: %s\\n", pkg_buf);
            *signature_index = 0;
            return true;
        }
    }
    return false;"""
    if hook_target in content and "pkg_buf" not in content:
        content = content.replace(hook_target, hook_replacement)
        with open(apk_sign_path, "w") as f:
            f.write(content)
        print("✅ Patched " + apk_sign_path + " with universal manager package verification")
    else:
        print("ℹ️ " + apk_sign_path + " already patched or target signature pattern handled")
' 2>/dev/null || true

    echo "CONFIG_KSU=y" >> "arch/arm64/configs/${DEFCONFIG}"
    echo "CONFIG_KSU_SUSFS=y" >> "arch/arm64/configs/${DEFCONFIG}"
    echo "CONFIG_KSU_MULTI_MANAGER_SUPPORT=y" >> "arch/arm64/configs/${DEFCONFIG}"
    echo "CONFIG_THREAD_INFO_IN_TASK=y" >> "arch/arm64/configs/${DEFCONFIG}"
    # Bake FinaSU manager cert for FinaSU-manager compatibility on KowSU builds
    prepare_finasu_cert

    echo "[+] RKSU / ReSukiSU Multi-Manager Non-GKI setup finished."
}

# ------------------------------------------
# 3b. FinaSU cert helper (for FinaSU + KowSU compatibility)
# ------------------------------------------
prepare_finasu_cert() {
    if [ -n "${FINASU_CERT_SIZE:-}" ] && [ -n "${FINASU_CERT_HASH:-}" ]; then
        echo "[*] FinaSU manager cert already prepared (size=${FINASU_CERT_SIZE})"
        return 0
    fi
    # Ensure extract_manager_cert.py is available (script runs from kernel/)
    if [ ! -f "extract_manager_cert.py" ]; then
        if [ -f "${GITHUB_WORKSPACE:-}/patches/extract_manager_cert.py" ]; then
            cp "${GITHUB_WORKSPACE}/patches/extract_manager_cert.py" ./extract_manager_cert.py
        elif [ -f "../patches/extract_manager_cert.py" ]; then
            cp "../patches/extract_manager_cert.py" ./extract_manager_cert.py
        else
            echo "⚠️ [WARN] extract_manager_cert.py missing; skipping FinaSU manager cert embedding (FinaSU manager compat disabled for this build)."
            return 0
        fi
    fi
    mkdir -p FinaSU
    local FINASU_APK_URL
    FINASU_APK_URL=$(curl -s https://api.github.com/repos/LyraVoid/FinaSU/releases/latest | grep "browser_download_url.*\.apk" | head -n 1 | cut -d '"' -f 4)
    if [ -z "${FINASU_APK_URL}" ]; then
        FINASU_APK_URL="https://github.com/LyraVoid/FinaSU/releases/download/v2.2.2/FinaSU_v2.2.2_33467-release.apk"
        echo "[!] GitHub API lookup failed; using pinned v2.2.2 manager APK URL."
    fi
    if [ ! -f "FinaSU/manager.apk" ]; then
        echo "[*] Downloading FinaSU manager APK for cert: ${FINASU_APK_URL}"
        if ! curl -sL --fail --retry 3 --max-time 300 -o FinaSU/manager.apk "${FINASU_APK_URL}"; then
            echo "⚠️ [WARN] FinaSU manager APK download failed; skipping FinaSU manager cert embedding."
            return 0
        fi
    fi
    local CERT_INFO
    CERT_INFO=$(python3 extract_manager_cert.py FinaSU/manager.apk | head -n 1) || true
    FINASU_CERT_SIZE=$(echo "${CERT_INFO}" | awk '{print $1}')
    FINASU_CERT_HASH=$(echo "${CERT_INFO}" | awk '{print $2}')
    if [ -z "${FINASU_CERT_SIZE}" ] || [ -z "${FINASU_CERT_HASH}" ]; then
        echo "⚠️ [WARN] Could not extract FinaSU manager signing cert; skipping FinaSU manager cert embedding."
        FINASU_CERT_SIZE=""; FINASU_CERT_HASH=""
        return 0
    fi
    export FINASU_CERT_SIZE FINASU_CERT_HASH
    echo "[+] FinaSU manager cert ready (slot 2): size=${FINASU_CERT_SIZE} sha256=${FINASU_CERT_HASH}"
}

# ------------------------------------------
# 3b. FinaSU (LyraVoid) Setup Function
# ------------------------------------------
inject_finasu() {
    if [ -L "drivers/kernelsu" ] && [ -f "FinaSU/kernel/Kbuild" ]; then
        echo "[*] FinaSU source already present, skipping re-injection..."
        prepare_finasu_cert
        return 0
    fi
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "⚡ Injecting FinaSU (v2.2.2) built-in driver (SUSFS v2.3.0 ships in-tree)..."
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    if [ ! -f "fs/susfs.c" ]; then
        echo "❌ [ERROR] fs/susfs.c missing: pinned kernel tree must ship SUSFS kernel-side."
        exit 1
    fi
    rm -rf FinaSU
    git clone --depth 1 --branch v2.2.2 https://github.com/LyraVoid/FinaSU.git FinaSU || exit 1
    if [ ! -f "FinaSU/kernel/Kbuild" ]; then
        echo "❌ [ERROR] FinaSU checkout incomplete (FinaSU/kernel/Kbuild missing)."
        exit 1
    fi
    # 4.19 compat: MODULE_IMPORT_NS is unavailable/quoted differently on this tree.
    python3 - <<'PY'
path = "FinaSU/kernel/core/init.c"
t = open(path).read()
old = """#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 13, 0)
MODULE_IMPORT_NS("VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver");
MODULE_IMPORT_NS("ANDROID_GKI_VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver");
#else
MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver);
#endif"""
new = """#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 13, 0)
MODULE_IMPORT_NS("VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver");
MODULE_IMPORT_NS("ANDROID_GKI_VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver");
#elif defined(MODULE_IMPORT_NS)
MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver);
#endif"""
if old not in t:
    raise SystemExit("FinaSU MODULE_IMPORT_NS compat patch anchor not found")
open(path, "w").write(t.replace(old, new))
print("[+] Patched FinaSU init.c for 4.19 MODULE_IMPORT_NS compatibility")
PY
    # 4.19 compat: file_wrapper uses iopoll/remap_file_range not present on 4.19.
    python3 - <<'PY'
path = "FinaSU/kernel/infra/file_wrapper.c"
t = open(path).read()

old = """#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 1, 0)
static int ksu_wrapper_iopoll(struct kiocb *kiocb, struct io_comp_batch *icb, unsigned int v)
{
    struct ksu_file_wrapper *data = kiocb->ki_filp->private_data;
    struct file *orig = data->orig;
    kiocb->ki_filp = orig;
    return orig->f_op->iopoll(kiocb, icb, v);
}
#else
static int ksu_wrapper_iopoll(struct kiocb *kiocb, bool spin)
{
    struct ksu_file_wrapper *data = kiocb->ki_filp->private_data;
    struct file *orig = data->orig;
    kiocb->ki_filp = orig;
    return orig->f_op->iopoll(kiocb, spin);
}
#endif"""
new = """#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 1, 0)
static int ksu_wrapper_iopoll(struct kiocb *kiocb, struct io_comp_batch *icb, unsigned int v)
{
    struct ksu_file_wrapper *data = kiocb->ki_filp->private_data;
    struct file *orig = data->orig;
    kiocb->ki_filp = orig;
    return orig->f_op->iopoll(kiocb, icb, v);
}
#elif LINUX_VERSION_CODE >= KERNEL_VERSION(5, 1, 0)
static int ksu_wrapper_iopoll(struct kiocb *kiocb, bool spin)
{
    struct ksu_file_wrapper *data = kiocb->ki_filp->private_data;
    struct file *orig = data->orig;
    kiocb->ki_filp = orig;
    return orig->f_op->iopoll(kiocb, spin);
}
#endif"""
if old not in t:
    raise SystemExit("FinaSU file_wrapper iopoll def anchor not found")
t = t.replace(old, new)

old = """    p->ops.iopoll = fp->f_op->iopoll ? ksu_wrapper_iopoll : NULL;"""
new = """#if LINUX_VERSION_CODE >= KERNEL_VERSION(5, 1, 0)
    p->ops.iopoll = fp->f_op->iopoll ? ksu_wrapper_iopoll : NULL;
#endif"""
if old not in t:
    raise SystemExit("FinaSU file_wrapper iopoll op anchor not found")
t = t.replace(old, new)

old = """// no REMAP_FILE_DEDUP: use file_in
// https://cs.android.com/android/kernel/superproject/+/common-android-mainline:common/fs/read_write.c;l=1598-1599;drc=398da7defe218d3e51b0f3bdff75147e28125b60
// https://cs.android.com/android/kernel/superproject/+/common-android-mainline:common/fs/remap_range.c;l=403-404;drc=398da7defe218d3e51b0f3bdff75147e28125b60
// REMAP_FILE_DEDUP: use file_out
// https://cs.android.com/android/kernel/superproject/+/common-android-mainline:common/fs/remap_range.c;l=483-484;drc=398da7defe218d3e51b0f3bdff75147e28125b60
static loff_t ksu_wrapper_remap_file_range(struct file *file_in, loff_t pos_in, struct file *file_out, loff_t pos_out,
                                           loff_t len, unsigned int remap_flags)
{
    if (remap_flags & REMAP_FILE_DEDUP) {
        struct ksu_file_wrapper *data = file_out->private_data;
        struct file *orig = data->orig;
        return orig->f_op->remap_file_range(file_in, pos_in, orig, pos_out, len, remap_flags);
    } else {
        struct ksu_file_wrapper *data = file_in->private_data;
        struct file *orig = data->orig;
        return orig->f_op->remap_file_range(orig, pos_in, file_out, pos_out, len, remap_flags);
    }
}"""
new = """#if LINUX_VERSION_CODE >= KERNEL_VERSION(4, 20, 0)
// no REMAP_FILE_DEDUP: use file_in
// https://cs.android.com/android/kernel/superproject/+/common-android-mainline:common/fs/read_write.c;l=1598-1599;drc=398da7defe218d3e51b0f3bdff75147e28125b60
// https://cs.android.com/android/kernel/superproject/+/common-android-mainline:common/fs/remap_range.c;l=403-404;drc=398da7defe218d3e51b0f3bdff75147e28125b60
// REMAP_FILE_DEDUP: use file_out
// https://cs.android.com/android/kernel/superproject/+/common-android-mainline:common/fs/remap_range.c;l=483-484;drc=398da7defe218d3e51b0f3bdff75147e28125b60
static loff_t ksu_wrapper_remap_file_range(struct file *file_in, loff_t pos_in, struct file *file_out, loff_t pos_out,
                                           loff_t len, unsigned int remap_flags)
{
    if (remap_flags & REMAP_FILE_DEDUP) {
        struct ksu_file_wrapper *data = file_out->private_data;
        struct file *orig = data->orig;
        return orig->f_op->remap_file_range(file_in, pos_in, orig, pos_out, len, remap_flags);
    } else {
        struct ksu_file_wrapper *data = file_in->private_data;
        struct file *orig = data->orig;
        return orig->f_op->remap_file_range(orig, pos_in, file_out, pos_out, len, remap_flags);
    }
}
#endif"""
if old not in t:
    raise SystemExit("FinaSU file_wrapper remap def anchor not found")
t = t.replace(old, new)

old = """    p->ops.remap_file_range = fp->f_op->remap_file_range ? ksu_wrapper_remap_file_range : NULL;"""
new = """#if LINUX_VERSION_CODE >= KERNEL_VERSION(4, 20, 0)
    p->ops.remap_file_range = fp->f_op->remap_file_range ? ksu_wrapper_remap_file_range : NULL;
#endif"""
if old not in t:
    raise SystemExit("FinaSU file_wrapper remap op anchor not found")
t = t.replace(old, new)

open(path, "w").write(t)
print("[+] Patched FinaSU file_wrapper.c for 4.19 (no iopoll/remap_file_range)")
PY
    # 4.19 / SUSFS v2.3.0 compat: FinaSU v2.2.2 targets SUSFS v2.4.0+ APIs that are absent in this tree.
    python3 - <<'PY'
import pathlib

# path_hide.c: susfs_is_fuse_dirent_sus_path() is not present in SUSFS v2.3.0 (AstideLabs tree).
p = pathlib.Path("FinaSU/kernel/feature/path_hide.c")
t = p.read_text()
old = """#ifdef CONFIG_KSU_SUSFS_SUS_PATH
extern bool susfs_is_fuse_dirent_sus_path(struct super_block *sb, u64 ino);
#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 6, 0)
extern bool susfs_is_inode_sus_path(struct mnt_idmap *idmap, struct inode *inode);
#else
extern bool susfs_is_inode_sus_path(struct inode *inode);
#endif
#endif"""
new = """#ifdef CONFIG_KSU_SUSFS_SUS_PATH
#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 6, 0)
extern bool susfs_is_inode_sus_path(struct mnt_idmap *idmap, struct inode *inode);
#else
extern bool susfs_is_inode_sus_path(struct inode *inode);
#endif
#endif"""
if old not in t:
    raise SystemExit("FinaSU path_hide extern anchor not found")
t = t.replace(old, new)
old = """    if (!inode)
        return susfs_is_fuse_dirent_sus_path(sb, ino);"""
new = """    if (!inode)
        return false; /* SUSFS v2.3.0: no fuse dirent sus_path helper */"""
if old not in t:
    raise SystemExit("FinaSU path_hide fuse_dirent anchor not found")
p.write_text(t.replace(old, new))
print("[+] Patched FinaSU path_hide.c for SUSFS v2.3.0 (no susfs_is_fuse_dirent_sus_path)")

# pkg_observer.c: susfs_parse_priority_app_strings() is SUSFS v2.4.0+ only.
p = pathlib.Path("FinaSU/kernel/manager/pkg_observer.c")
t = p.read_text()
old = """#if defined(CONFIG_KSU_SUSFS) && defined(CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER) &&                                      \
    (LINUX_VERSION_CODE >= KERNEL_VERSION(5, 7, 0) || defined(KSU_OPTIONAL_SELINUX_INODE))
    susfs_parse_priority_app_strings();
#endif"""
new = """#if defined(CONFIG_KSU_SUSFS) && defined(CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER) && \
    defined(SUSFS_HAS_PRIORITY_UID_FILTER) && \
    (LINUX_VERSION_CODE >= KERNEL_VERSION(5, 7, 0) || defined(KSU_OPTIONAL_SELINUX_INODE))
    susfs_parse_priority_app_strings();
#endif"""
if old not in t:
    raise SystemExit("FinaSU pkg_observer priority anchor not found")
p.write_text(t.replace(old, new))
print("[+] Patched FinaSU pkg_observer.c for SUSFS v2.3.0 (no priority uid filter parser)")

# extension/susfs.c: CMD_SUSFS_SET_PRIORITY_UID_FILTER is not present in SUSFS v2.3.0 headers.
p = pathlib.Path("FinaSU/kernel/extension/susfs.c")
t = p.read_text()
old = """#ifdef CMD_SUSFS_SET_PRIORITY_UID_FILTER
    case CMD_SUSFS_SET_PRIORITY_UID_FILTER:
        susfs_set_priority_uid_filter(arg);
        return 0;
#endif"""
new = """#if defined(CMD_SUSFS_SET_PRIORITY_UID_FILTER) && defined(SUSFS_HAS_PRIORITY_UID_FILTER)
    case CMD_SUSFS_SET_PRIORITY_UID_FILTER:
        susfs_set_priority_uid_filter(arg);
        return 0;
#endif"""
if old not in t:
    raise SystemExit("FinaSU extension/susfs priority anchor not found")
p.write_text(t.replace(old, new))
print("[+] Patched FinaSU extension/susfs.c for SUSFS v2.3.0 (no priority uid filter cmd)")
PY
    rm -rf drivers/kernelsu
    ln -sfn "$(realpath --relative-to=drivers FinaSU/kernel)" drivers/kernelsu
    # Fix stale/broken hook line from older script versions (literal '\
    if ! grep -q 'source "drivers/kernelsu/Kconfig"' drivers/Kconfig; then
        python3 - <<'PYEOF'
path = "drivers/Kconfig"
text = open(path).read()
needle = "endmenu"
idx = text.find(needle)
if idx == -1:
    raise SystemExit("drivers/Kconfig: endmenu anchor not found")
text = text[:idx] + 'source "drivers/kernelsu/Kconfig"\n' + text[idx:]
open(path, "w").write(text)
print("[+] Sourced drivers/kernelsu/Kconfig (before first endmenu)")
PYEOF
    fi
    # Copy FinaSU<->SUSFS compat shim into fs/ (always compiled, alongside fs/susfs.o)
    cp "finasu_susfs_compat.c" fs/finasu_susfs_compat.c
    if ! grep -q "finasu_susfs_compat.o" fs/Makefile; then
        printf '
obj-y += finasu_susfs_compat.o
' >> fs/Makefile
        echo "[+] Added finasu_susfs_compat.o to fs/Makefile"
    fi
    prepare_finasu_cert
    if [ -z "${FINASU_CERT_SIZE:-}" ] || [ -z "${FINASU_CERT_HASH:-}" ]; then
        echo "❌ [ERROR] FinaSU build requires FinaSU manager signing cert (size/hash)."
        exit 1
    fi
    echo "CONFIG_KSU=y" >> "arch/arm64/configs/${DEFCONFIG}"
    echo "[+] FinaSU setup finished."
}

# ------------------------------------------
# 4. Native FakeDreamer Adreno 650 Undervolt & Speed Bins (150MHz - 670MHz)
# ------------------------------------------
echo "[*] Applying Native FakeDreamer GPU Undervolt (150MHz - 670MHz) & Speed Bins..."
if [ -f "kona-v2-gpu.dtsi" ]; then
    cp -f kona-v2-gpu.dtsi arch/arm64/boot/dts/vendor/qcom/kona-v2-gpu.dtsi
    echo "[+] Copied FakeDreamer kona-v2-gpu.dtsi into kernel tree"
fi

cat > arch/arm64/boot/dts/vendor/qcom/kona-v2.1-gpu.dtsi << 'EOF'
&msm_gpu {
	qcom,chipid = <0x06050002>;
};
EOF
echo "[+] kona-v2.1-gpu.dtsi set to pure FakeDreamer chipid override"

# ------------------------------------------
# 5. Inject EXTREME+ Governor (Stock schedutil + EKM profiles)
# ------------------------------------------
echo "[*] Injecting stock-schedutil-based EXTREME+ Governor into kernel/sched/..."
if [ -f "cpufreq_extreme_plus.c" ]; then
    cp -f cpufreq_extreme_plus.c kernel/sched/cpufreq_extreme_plus.c
    echo "[+] Copied cpufreq_extreme_plus.c to kernel/sched/"
fi

if ! grep -q "cpufreq_extreme_plus.o" kernel/sched/Makefile; then
    echo 'obj-$(CONFIG_CPU_FREQ_GOV_EXTREME_PLUS) += cpufreq_extreme_plus.o' >> kernel/sched/Makefile
    echo "[+] Hooked cpufreq_extreme_plus.o into kernel/sched/Makefile"
fi

python3 -c '
path_kconfig = "drivers/cpufreq/Kconfig"
with open(path_kconfig, "r") as f:
    text = f.read()

gov_choice = """config CPU_FREQ_DEFAULT_GOV_EXTREME_PLUS
\tbool "extreme+"
\tdepends on SMP
\tselect CPU_FREQ_GOV_EXTREME_PLUS
\tselect CPU_FREQ_GOV_PERFORMANCE
\thelp
\t  Use the "extreme+" CPUFreq governor by default. It keeps the
\t  AstideLabs CAF/WALT schedutil algorithm and adds the EKM profile
\t  ceiling to all three clusters.
"""

gov_def = """config CPU_FREQ_GOV_EXTREME_PLUS
\tbool "\x27extreme+\x27 cpufreq policy governor"
\tdepends on CPU_FREQ && SMP
\tselect CPU_FREQ_GOV_SCHEDUTIL
\tselect CPU_FREQ_GOV_ATTR_SET
\tselect IRQ_WORK
\thelp
\t  Stock AstideLabs CAF/WALT schedutil algorithm with an EKM profile
\t  layer. Little, Gold and Prime all scale with stock schedutil;
\t  the selected profile only limits the maximum frequency.
"""

if "CPU_FREQ_GOV_EXTREME_PLUS" not in text:
    text = text.replace("config CPU_FREQ_DEFAULT_GOV_SCHEDUTIL", gov_choice + "\nconfig CPU_FREQ_DEFAULT_GOV_SCHEDUTIL")
    text = text.replace("config CPU_FREQ_GOV_SCHEDUTIL", gov_def + "\nconfig CPU_FREQ_GOV_SCHEDUTIL")
    with open(path_kconfig, "w") as f:
        f.write(text)
    print("✅ Injected EXTREME+ governor definitions into drivers/cpufreq/Kconfig")
else:
    print("ℹ️ EXTREME+ governor already in drivers/cpufreq/Kconfig")
'

# ------------------------------------------
# 5b. ZRAM ZSTD level 3
# ------------------------------------------
echo "[*] Switching ZRAM to ZSTD level 3 (LZO remains as vendor-ABI fallback)..."
if [ -f "apply-zram-zstd.py" ]; then
    python3 apply-zram-zstd.py
else
    echo "❌ [ERROR] apply-zram-zstd.py is missing."
    exit 1
fi

# ------------------------------------------
# 6. Apply Performance, EAS, Charging & VM Patches
# ------------------------------------------
if [ -f "apply-cpu-cap.py" ]; then
    echo "[*] Ensuring full-range 3.19 GHz Prime Core driver & DTS alignment..."
    python3 apply-cpu-cap.py 3187200
fi

if [ -f "apply-fastcharge-bypass.py" ]; then
    echo "[*] Applying safe PD/PPS Fast Charge & Thermal DTS Stepping patches..."
    python3 apply-fastcharge-bypass.py
fi

if [ -f "apply-bootloader-spoof.py" ]; then
    echo "[*] Applying bootloader spoofing kernel hooks..."
    python3 apply-bootloader-spoof.py . || true
fi

if [ -f "apply-eas-tuning.py" ]; then
    echo "[*] Applying EAS Energy Model & Capacity Margin Tuning..."
    python3 apply-eas-tuning.py arch/arm64/boot/dts/vendor/qcom/kona.dtsi || echo "⚠️ EAS tuning failed, continuing..."
fi

if [ -f "apply-vmscan-critical.py" ]; then
    echo "[*] Applying Critical Task Direct Reclaim Anti-Stutter Patch (Google ACK fix)..."
    python3 apply-vmscan-critical.py mm/vmscan.c || echo "⚠️ vmscan patch skipped"
fi

if [ -f "apply-millet-compat.py" ]; then
    echo "[*] Applying Xiaomi HyperOS 4 / MIUI Universal Millet Dual-ABI Compatibility Patch..."
    python3 apply-millet-compat.py . || echo "⚠️ Millet patch skipped"
fi

# Hardening fs/susfs.c against Clang -Wunused-variable / -Wunused-function when features are disabled
if [ -f "fs/susfs.c" ]; then
    echo "[*] Hardening fs/susfs.c against Clang -Wunused warnings..."
    python3 -c '
with open("fs/susfs.c", "r") as f:
    c = f.read()
c = c.replace("size_t copied_size = 0;", "size_t copied_size __maybe_unused = 0;")
c = c.replace("char *buf_ptr = NULL;", "char *buf_ptr __maybe_unused = NULL;")
c = c.replace("static int copy_config_to_buf", "static int __maybe_unused copy_config_to_buf")
with open("fs/susfs.c", "w") as f:
    f.write(c)
print("✅ Hardened fs/susfs.c with __maybe_unused annotations")
' || true
fi

if [ -f "fs/Makefile" ] && ! grep -q "CFLAGS_susfs.o" fs/Makefile; then
    echo "CFLAGS_susfs.o += -Wno-unused-variable -Wno-unused-function -Wno-unused-but-set-variable" >> fs/Makefile
    echo "[+] Added CFLAGS_susfs.o warning overrides to fs/Makefile"
fi


# ------------------------------------------
# 7. Clone AnyKernel3 Base Template (Clean AstideLabs / re-noroi / osm0sis)
# ------------------------------------------
echo "[*] Cloning clean AnyKernel3 base template..."
rm -rf anykernel_template
if ! git clone --depth=1 https://github.com/AstideLabs/AnyKernel3 -b kona anykernel_template; then
    echo "[!] Fallback to re-noroi AnyKernel3 (munch)..."
    if ! git clone --depth=1 https://github.com/re-noroi/anykernel3-test -b munch anykernel_template; then
        echo "[!] Fallback to osm0sis AnyKernel3..."
        git clone --depth=1 https://github.com/osm0sis/AnyKernel3 -b master anykernel_template
    fi
fi
rm -rf anykernel_template/.git
# Sanitize: Remove any lingering foreign trigger/flag files (*.dreamless, stale images/dtb)
find anykernel_template -type f -name "*.dreamless" -delete
rm -f anykernel_template/*.dreamless anykernel_template/*.img anykernel_template/*dtb*

# ==============================================================================
# MODULAR BUILD FUNCTION (HyperOS vs AOSP)
# ==============================================================================
build_target_os() {
    local OS="$1"
    local ROOT_TYPE="${2:-0}"
    local OS_UPPER=$(echo "$OS" | tr '[:lower:]' '[:upper:]')
    local ENABLE_KSU=0
    local ENABLE_SUSFS=0
    local ROOT_LABEL="Pure Clean Base"
    local ROOT_BANNER="Pure Clean Base (No Root)"
    local ZIP_SUFFIX="NoRoot"

    if [ "$ROOT_TYPE" == "1" ] || [ "$ROOT_TYPE" == "ksu_susfs" ]; then
        ENABLE_KSU=1
        ENABLE_SUSFS=1
        ROOT_LABEL="KowSU + SuSFS v2.3.0"
        ROOT_BANNER="KowSU + SuSFS v2.3.0 (Multi-Manager)"
        ZIP_SUFFIX="KowSU_SuSFS"
    elif [ "$ROOT_TYPE" == "2" ] || [ "$ROOT_TYPE" == "ksu_no_susfs" ]; then
        ENABLE_KSU=1
        ENABLE_SUSFS=0
        ROOT_LABEL="KowSU Multi-Manager (No SuSFS)"
        ROOT_BANNER="KowSU Multi-Manager (Clean / No SuSFS)"
        ZIP_SUFFIX="KowSU_NoSuSFS"
    elif [ "$ROOT_TYPE" == "3" ] || [ "$ROOT_TYPE" == "finasu" ]; then
        ENABLE_KSU=1
        ENABLE_SUSFS=2
        ROOT_LABEL="FinaSU (LyraVoid) + SuSFS"
        ROOT_BANNER="FinaSU + SuSFS (LyraVoid)"
        ZIP_SUFFIX="FinaSU_SuSFS"
    fi
    local OUT_DIR="${KERNEL_DIR}/out_${OS}"
    local MAKE_OPTS=(
        O="${OUT_DIR}"
        ARCH="${ARCH}"
        SUBARCH="${SUBARCH}"
        LLVM=1
        LLVM_IAS=1
        CC="ccache clang"
        HOSTCC="ccache clang"
        CROSS_COMPILE="${CROSS_COMPILE}"
        CROSS_COMPILE_ARM32="${CROSS_COMPILE_ARM32}"
    )
    # Embed FinaSU manager cert for FinaSU-manager compatibility on ALL rooted builds.
    # FinaSU uses slot 2 (KSU_EXPECTED_SIZE2/HASH2 + release flag); ReSukiSU/KowSU ignores those
    # and instead supports its custom PR-build slot (EXPECTED_PR_BUILD_SIZE/HASH), which is
    # cryptographically verified alongside all built-in manager certs.
    if [ -n "${FINASU_CERT_SIZE:-}" ] && [ -n "${FINASU_CERT_HASH:-}" ]; then
        if [ "$ROOT_TYPE" == "3" ] || [ "$ROOT_TYPE" == "finasu" ]; then
            MAKE_OPTS+=(KSU_EXPECTED_SIZE2="${FINASU_CERT_SIZE}" KSU_EXPECTED_HASH2="${FINASU_CERT_HASH}" KSU_SECOND_SIGNATURE_RELEASE=1)
        else
            MAKE_OPTS+=(KSU_EXPECTED_PR_BUILD_SIZE="${FINASU_CERT_SIZE}" KSU_EXPECTED_PR_BUILD_HASH="${FINASU_CERT_HASH}")
        fi
    fi
    # FinaSU driver also requires mandatory preinit runner
    if [ "$ROOT_TYPE" == "3" ] || [ "$ROOT_TYPE" == "finasu" ]; then
        MAKE_OPTS+=(KSU_REQUIRE_PREINIT=1)
    fi


    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "🔨 Starting Kernel Compilation for ${DEVICE_NAME} (Target: ${OS_UPPER} | ${ROOT_LABEL})"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

    rm -rf "${OUT_DIR}"
    mkdir -p "${OUT_DIR}"

    echo "[*] Generating Defconfig (${DEFCONFIG}) for ${OS_UPPER}..."
    make -j"${TOTAL_CORES}" "${MAKE_OPTS[@]}" "${DEFCONFIG}"

    # 1. Baseband-guard
    scripts/config --file "${OUT_DIR}/.config" -e BBG

    # 2. Adreno TrustZone GPU Devfreq Governor & Bus Monitor
    scripts/config --file "${OUT_DIR}/.config" \
        -e PM_DEVFREQ \
        -e DEVFREQ_GOV_SIMPLE_ONDEMAND \
        -e DEVFREQ_GOV_PERFORMANCE \
        -e DEVFREQ_GOV_POWERSAVE \
        -e DEVFREQ_GOV_USERSPACE \
        -e DEVFREQ_GOV_PASSIVE \
        -e DEVFREQ_GOV_QCOM_ADRENO_TZ \
        -e DEVFREQ_GOV_QCOM_GPUBW_MON \
        -e QCOM_KGSL \
        -e QCOM_KGSL_IOMMU \
        --set-str QCOM_ADRENO_DEFAULT_GOVERNOR "msm-adreno-tz"

    # 3. ZRAM/swap: ZSTD level 3 is the default. LZO/LZO-RLE stay
    #    compiled only as vendor-module ABI fallbacks, never as the default.
    scripts/config --file "${OUT_DIR}/.config" \
        -e ZRAM \
        -e CRYPTO_ZSTD \
        -e ZSTD_COMMON \
        -e ZSTD_COMPRESS \
        -e ZSTD_DECOMPRESS \
        -e ZRAM_DEF_COMP_ZSTD \
        -d ZRAM_DEF_COMP_LZO \
        -d ZRAM_DEF_COMP_LZORLE \
        -d ZRAM_DEF_COMP_LZ4 \
        -d ZRAM_DEF_COMP_LZ4HC \
        -d ZRAM_DEF_COMP_842

    # 4. Stock AstideLabs schedutil + EKM profile layer
    scripts/config --file "${OUT_DIR}/.config" \
        -e CPU_FREQ_GOV_SCHEDUTIL \
        -e CPU_FREQ_GOV_EXTREME_PLUS \
        -e CPU_FREQ_DEFAULT_GOV_EXTREME_PLUS \
        -d CPU_FREQ_DEFAULT_GOV_PERFORMANCE \
        -d CPU_FREQ_DEFAULT_GOV_SCHEDUTIL \
        --set-str CPU_FREQ_DEFAULT_GOV "extreme+"

    # 5. TCP BBR Congestion Control & Lightweight Gaming Tunables
    scripts/config --file "${OUT_DIR}/.config" \
        -e TCP_CONG_BBR \
        -e DEFAULT_BBR \
        --set-str DEFAULT_TCP_CONG "bbr" \
        -e NET_SCH_FQ \
        -e NET_SCH_FQ_CODEL \
        -d TASK_IO_ACCOUNTING \
        -d BLK_DEV_IO_TRACE \
        -d SCHEDSTATS \
        -d PROVE_LOCKING \
        -d LOCKDEP \
        -d LOCK_STAT \
        -d DEBUG_KMEMLEAK \
        -d DEBUG_PREEMPT

    # 6. Root Configuration (ksu_susfs vs ksu_no_susfs vs noroot)
    if [ "$ENABLE_KSU" -eq 1 ]; then
        if [ "$ENABLE_SUSFS" -eq 1 ]; then
            echo "[*] Injecting Full RKSU / KowSU + SuSFS v2.3.0 Configuration into ${OS_UPPER} .config..."
            scripts/config --file "${OUT_DIR}/.config" \
                -e KSU \
                -e KSU_SUSFS \
                -d KSU_TRACEPOINT_HOOK \
                -d KSU_MANUAL_HOOK \
                -e KSU_MULTI_MANAGER_SUPPORT \
                -e THREAD_INFO_IN_TASK \
                -e KSU_SUSFS_SUS_PATH \
                -e KSU_SUSFS_SUS_MOUNT \
                -e KSU_SUSFS_SUS_KSTAT \
                -e KSU_SUSFS_SPOOF_UNAME \
                -e KSU_SUSFS_ENABLE_LOG \
                -e KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS \
                -e KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG \
                -e KSU_SUSFS_OPEN_REDIRECT \
                -e KSU_SUSFS_SUS_MAP \
                -d KSU_DISABLE_MANAGER \
                -d KSU_DISABLE_POLICY
        elif [ "$ENABLE_SUSFS" -eq 2 ]; then
            echo "[*] Injecting FinaSU (LyraVoid) Tracepoint + SuSFS v2.3.0 Configuration into ${OS_UPPER} .config..."
            scripts/config --file "${OUT_DIR}/.config" \
                -e KSU \
                -e KPROBES \
                -e KALLSYMS_ALL \
                -e EXT4_FS \
                -e HEADERS_INSTALL \
                -e THREAD_INFO_IN_TASK \
                -e KSU_HOOK_TRACEPOINT \
                -d KSU_HOOK_SUSFS_INLINE \
                -e KSU_SUSFS \
                -e KSU_SUSFS_SUS_PATH \
                -e KSU_SUSFS_SUS_MOUNT \
                -e KSU_SUSFS_SUS_KSTAT \
                -e KSU_SUSFS_SPOOF_UNAME \
                -e KSU_SUSFS_ENABLE_LOG \
                -e KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS \
                -e KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG \
                -e KSU_SUSFS_OPEN_REDIRECT \
                -e KSU_SUSFS_SUS_MAP \
                -e KSU_DYNAMIC_MANAGER \
                -d KSU_DISABLE_MANAGER \
                -d KSU_DISABLE_POLICY
        else
            echo "[*] Injecting KowSU Multi-Manager (Standard / No SuSFS Features) Configuration into ${OS_UPPER} .config..."
            scripts/config --file "${OUT_DIR}/.config" \
                -e KSU \
                -e KSU_SUSFS \
                -d KSU_TRACEPOINT_HOOK \
                -d KSU_MANUAL_HOOK \
                -e KSU_MULTI_MANAGER_SUPPORT \
                -e THREAD_INFO_IN_TASK \
                -d KSU_SUSFS_SUS_PATH \
                -d KSU_SUSFS_SUS_MOUNT \
                -d KSU_SUSFS_SUS_KSTAT \
                -d KSU_SUSFS_SPOOF_UNAME \
                -d KSU_SUSFS_ENABLE_LOG \
                -d KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS \
                -d KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG \
                -d KSU_SUSFS_OPEN_REDIRECT \
                -d KSU_SUSFS_SUS_MAP \
                -d KSU_DISABLE_MANAGER \
                -d KSU_DISABLE_POLICY
        fi
    else
        echo "[*] Disabling embedded KSU for Pure Clean Kernel (${OS_UPPER})..."
        scripts/config --file "${OUT_DIR}/.config" \
            -d KSU \
            -d KSU_SUSFS \
            -d KSU_TRACEPOINT_HOOK \
            -d KSU_MANUAL_HOOK \
            -d KSU_MULTI_MANAGER_SUPPORT
        sed -i '/CONFIG_KSU/d' "${OUT_DIR}/.config" 2>/dev/null || true
    fi

    # 7. Target-Specific Kernel Subsystems & Settings
    local LOCALVER
    local TITLE
    local ZIP_BASE
    local OS_BADGE

    if [ "$OS" == "hyperos" ]; then
        echo "[*] Injecting Xiaomi HyperOS / HyperOS 4 Subsystems..."
        LOCALVER="-Extreme++Gaming-HyperOS-BMW"
        TITLE="Extreme++Gaming BMW Edition [HyperOS] | POCO F4 (munch)"
        ZIP_BASE="EXTREME++Gaming_BMW_Edition_HyperOS"
        OS_BADGE="HyperOS 4 / HyperOS (Android 13–17)"

        scripts/config --file "${OUT_DIR}/.config" \
            --set-str STATIC_USERMODEHELPER_PATH /system/bin/micd \
            -e PERF_CRITICAL_RT_TASK \
            -e SF_BINDER \
            -e OVERLAY_FS \
            -e MIGT \
            -e MIGT_ENERGY_MODEL \
            -e MIHW \
            -e PACKAGE_RUNTIME_INFO \
            -e BINDER_OPT \
            -e KPERFEVENTS \
            -e PERF_HUMANTASK \
            -d LTO_CLANG \
            -e LTO_NONE \
            -d SHADOW_CALL_STACK \
            -e XIAOMI_MIUI \
            -d MI_MEMORY_SYSFS \
            -e TASK_DELAY_ACCT \
            -e MIUI_ZRAM_MEMORY_TRACKING \
            -e PERF_HELPER \
            -e BOOTUP_RECLAIM \
            -e MI_RECLAIM \
            -e RTMM \
            -e MILLET_CGROUP \
            -e MILLET_SIG \
            -e MILLET_BINDER \
            -e MILLET_PKG \
            -e MILLET_BINDER_GKI \
            -e MILLET_CORE \
            -e MILLET_HS \
            -e BINDER_PRIO \
            -d REKERNEL \
            -d REKERNEL_NETWORK \
            -d LTO_CLANG_THIN -d CFI_CLANG
    else
        echo "[*] Injecting Clean AOSP Subsystems (Android 16 & 17 Tested & Verified)..."
        LOCALVER="-Extreme++Gaming-AOSP-BMW"
        TITLE="Extreme++Gaming BMW Edition [AOSP A16/A17] | POCO F4 (munch)"
        ZIP_BASE="EXTREME++Gaming_BMW_Edition_AOSP"
        OS_BADGE="AOSP Custom ROMs (Android 13–17 / A16 & A17 Tested)"

        scripts/config --file "${OUT_DIR}/.config" \
            --set-str STATIC_USERMODEHELPER_PATH "" \
            -d XIAOMI_MIUI \
            -d MIGT \
            -d MIGT_ENERGY_MODEL \
            -d MIHW \
            -d SF_BINDER \
            -d RTMM \
            -d BOOTUP_RECLAIM \
            -d MI_RECLAIM \
            -d PERF_HELPER \
            -d PERF_HUMANTASK \
            -d PERF_CRITICAL_RT_TASK \
            -d MILLET_CGROUP \
            -d MILLET_SIG \
            -d MILLET_BINDER \
            -d MILLET_PKG \
            -d MILLET_BINDER_GKI \
            -d MILLET_CORE \
            -d MILLET_HS \
            -d BINDER_PRIO \
            -d PACKAGE_RUNTIME_INFO \
            -d BINDER_OPT \
            -d MIUI_ZRAM_MEMORY_TRACKING \
            -d MI_MEMORY_SYSFS \
            -e OVERLAY_FS \
            -e REKERNEL \
            -e REKERNEL_NETWORK \
            -d LTO_CLANG \
            -e LTO_NONE \
            -d SHADOW_CALL_STACK \
            -d LTO_CLANG_THIN -d CFI_CLANG
    fi

    scripts/config --file "${OUT_DIR}/.config" --set-str LOCALVERSION "${LOCALVER}"
    rm -f "${OUT_DIR}/include/config/kernel.release"
    make -j"${TOTAL_CORES}" "${MAKE_OPTS[@]}" olddefconfig

    # ZRAM must use ZSTD, not the legacy LZO/LZO-RLE default. LZO symbols
    # remain available only for stock vendor-module ABI compatibility.
    if ! grep -q '^CONFIG_ZRAM=y' "${OUT_DIR}/.config" ||
       ! grep -q '^CONFIG_CRYPTO_ZSTD=y' "${OUT_DIR}/.config" ||
       ! grep -q '^CONFIG_ZSTD_COMPRESS=y' "${OUT_DIR}/.config" ||
       ! grep -q '^CONFIG_ZSTD_DECOMPRESS=y' "${OUT_DIR}/.config" ||
       ! grep -q '^CONFIG_ZRAM_DEF_COMP_ZSTD=y' "${OUT_DIR}/.config"; then
        echo "❌ [ERROR] ZSTD ZRAM support was not enabled."
        grep '^CONFIG_\(CRYPTO_ZSTD\|ZSTD_\|ZRAM_DEF_COMP\)' "${OUT_DIR}/.config" || true
        exit 1
    fi
    if grep -q '^CONFIG_ZRAM_DEF_COMP_\(LZO\|LZORLE\|LZ4\|LZ4HC\|842\)=y' "${OUT_DIR}/.config"; then
        echo "❌ [ERROR] A legacy ZRAM compressor is still selected as default."
        grep '^CONFIG_ZRAM_DEF_COMP' "${OUT_DIR}/.config" || true
        exit 1
    fi
    if ! grep -q 'compression_level' crypto/zstd.c ||
       ! grep -q 'ZSTD_MAX_SAFE_LEVEL' crypto/zstd.c ||
       ! grep -q 'ZSTD_DEF_LEVEL[[:space:]]*3' crypto/zstd.c; then
        echo "❌ [ERROR] ZSTD level-3 tunable or max-level workspace guard was not applied."
        exit 1
    fi

    # EXTREME+ must always be the active default governor on boot.
    # 4.19 selects the default through this Kconfig choice; it does not
    # define a CONFIG_CPU_FREQ_DEFAULT_GOV string.
    if ! grep -q '^CONFIG_CPU_FREQ_GOV_EXTREME_PLUS=y' "${OUT_DIR}/.config" ||
       ! grep -q '^CONFIG_CPU_FREQ_DEFAULT_GOV_EXTREME_PLUS=y' "${OUT_DIR}/.config"; then
        echo "❌ [ERROR] EXTREME+ is not configured as the active default governor on boot."
        grep '^CONFIG_CPU_FREQ_DEFAULT_GOV' "${OUT_DIR}/.config" || true
        exit 1
    fi

    # FinaSU must be built-in (Tracepoint backend) with SUSFS enabled.
    if [ "$ROOT_TYPE" == "3" ] || [ "$ROOT_TYPE" == "finasu" ]; then
        for sym in CONFIG_KSU CONFIG_KPROBES CONFIG_KALLSYMS_ALL CONFIG_KSU_HOOK_TRACEPOINT CONFIG_KSU_SUSFS; do
            if ! grep -qx "${sym}=y" "${OUT_DIR}/.config"; then
                echo "❌ [ERROR] FinaSU requires ${sym}=y (check .config after olddefconfig)."
                grep '^CONFIG_\(KSU\|KPROBES\|KALLSYMS_ALL\)' "${OUT_DIR}/.config" || true
                exit 1
            fi
        done
        echo "✅ FinaSU config gate passed (KSU=y Tracepoint + SUSFS; manager cert slot2 size: ${FINASU_CERT_SIZE})"
    fi

    # 7b. FinaSU preinit runner needs UAPI headers in the objtree.
    if [ "$ROOT_TYPE" == "3" ] || [ "$ROOT_TYPE" == "finasu" ]; then
        echo "[*] Installing UAPI headers for FinaSU preinit (headers_install)..."
        make -j"${TOTAL_CORES}" "${MAKE_OPTS[@]}" headers_install
    fi

    # 8. Compile Master DTB Table & DTBO
    echo "[*] Compiling ${OS_UPPER} Master DTB Table & DTBO Image..."
    make -j"${TOTAL_CORES}" "${MAKE_OPTS[@]}" dtbs dtbo.img dtb

    # 9. Compile Master Kernel Image
    echo "[*] Compiling ${OS_UPPER} Master Kernel Image (3.19 GHz Monster Peak)..."
    make -j"${TOTAL_CORES}" "${MAKE_OPTS[@]}" Image

    if [ ! -f "${OUT_DIR}/arch/arm64/boot/Image" ]; then
        echo "❌ [ERROR] ${OS_UPPER} Master Kernel Image did NOT compile!"
        exit 1
    fi
    if [ "$ENABLE_KSU" -eq 1 ]; then
        if [ ! -f "${OUT_DIR}/drivers/kernelsu/built-in.a" ] && [ ! -f "${OUT_DIR}/drivers/kernelsu/kernelsu.o" ]; then
            echo "❌ [ERROR] KSU was enabled but no drivers/kernelsu build artifact was produced (drivers/kernelsu was not compiled in)."
            echo "           Check drivers/Makefile hook, drivers/kernelsu symlink, and CONFIG_KSU value in ${OUT_DIR}/.config."
            exit 1
        fi
        echo "✅ KSU driver artifact present: $(ls -1 ${OUT_DIR}/drivers/kernelsu/built-in.a ${OUT_DIR}/drivers/kernelsu/*.o 2>/dev/null | head -n 5 | tr '\n' ' ')"
    fi
    echo "✅ [SUCCESS] ${OS_UPPER} Image compiled successfully ($(du -h "${OUT_DIR}/arch/arm64/boot/Image" | cut -f1))"

    # 10. AnyKernel3 Packaging for Target
    local AK_DIR="${KERNEL_DIR}/anykernel_${OS}"
    rm -rf "${AK_DIR}"
    cp -r anykernel_template "${AK_DIR}"
    # Safety cleanup: Ensure zero unwanted trigger/dreamless files exist in the flashable zip
    find "${AK_DIR}" -type f -name "*.dreamless" -delete
    rm -f "${AK_DIR}"/*.dreamless "${AK_DIR}"/*.img "${AK_DIR}"/dtb*

    cp "${OUT_DIR}/arch/arm64/boot/Image" "${AK_DIR}/Image"
    if [ -f "${OUT_DIR}/arch/arm64/boot/dtb" ]; then
        cp "${OUT_DIR}/arch/arm64/boot/dtb" "${AK_DIR}/dtb"
    elif [ -f "${OUT_DIR}/arch/arm64/boot/dtb.img" ]; then
        cp "${OUT_DIR}/arch/arm64/boot/dtb.img" "${AK_DIR}/dtb"
    else
        cat ${OUT_DIR}/arch/arm64/boot/dts/vendor/qcom/*.dtb > "${AK_DIR}/dtb"
    fi

    # anykernel.sh for target
    cat > "${AK_DIR}/anykernel.sh" << EOF
### AnyKernel3 Ramdisk Mod Script
## EXTREME++ ${OS_UPPER} Kernel for POCO F4 (munch) - BMW Edition

properties() { '
kernel.string=${TITLE}
do.devicecheck=0
do.modules=0
do.systemless=1
do.cleanup=1
do.cleanuponabort=0
device.name1=munch
device.name2=munchin
device.name3=POCO F4
device.name4=22021211RG
device.name5=22021211RI
supported.versions=13-17
'; }

# -------------------------------------------------------------
# Dynamic Block Partition Detection
# -------------------------------------------------------------
if [ -e /dev/block/bootdevice/by-name/boot ] || [ -e /dev/block/bootdevice/by-name/boot_a ]; then
    BOOT_BLOCK=/dev/block/bootdevice/by-name/boot;
    VENDOR_BOOT_BLOCK=/dev/block/bootdevice/by-name/vendor_boot;
elif [ -e /dev/block/by-name/boot ] || [ -e /dev/block/by-name/boot_a ]; then
    BOOT_BLOCK=/dev/block/by-name/boot;
    VENDOR_BOOT_BLOCK=/dev/block/bootdevice/by-name/vendor_boot;
else
    BOOT_BLOCK=boot;
    VENDOR_BOOT_BLOCK=vendor_boot;
fi

# Universal Shell Variables (Both UPPERCASE and lowercase for 100% AK3 compatibility)
BLOCK=\$BOOT_BLOCK;
block=\$BOOT_BLOCK;
IS_SLOT_DEVICE=auto;
is_slot_device=1;
RAMDISK_COMPRESSION=auto;
ramdisk_compression=auto;
PATCH_VBMETA_FLAG=auto;
patch_vbmeta_flag=0;
NO_BLOCK_DISPLAY=1;
no_block_display=1;

# Import AnyKernel core methods & setup
. tools/ak3-core.sh;

# =============================================================
# EXTREME++ CYBERPUNK BANNER & SYSTEM METADATA
# =============================================================
ui_print " ";
ui_print " ══════════════════════════════════════════════";
ui_print "   ______      __                              ";
ui_print "  / ____/  __ / /_ _____ ___   ____ ___ ___    ";
ui_print " / __/ | |/_// __// ___// _ \\ / __ '__// _ \\   ";
ui_print "/ /___ _>  < / /_ / /   /  __// / / / /  __/   ";
ui_print "\\____//_/|_| \\__//_/    \\___//_/ /_/ / \\___/   ";
ui_print "                 [ + + ]                       ";
ui_print " ══════════════════════════════════════════════";
ui_print "  🏎️  EDITION : BMW Gaming Edition (${OS_UPPER}) ";
ui_print "  👑  AUTHOR  : Extreme++ by @pandey_ji_8      ";
ui_print "  📱  DEVICE  : POCO F4 (munch) | ${OS_UPPER}  ";
ui_print "  ⚡  CLOCK   : 3.19 GHz Unlocked Monster Peak ";
ui_print "  🚀  PROFILES: In-Kernel Dynamic Switcher     ";
ui_print "  🛡️  ROOT    : ${ROOT_BANNER} ";
ui_print " ══════════════════════════════════════════════";
ui_print " ";
sleep 1;

# =============================================================
# 4-STAGE FLASHING ANIMATION & INSTALLATION PROGRESS
# =============================================================
ui_print "  [1/4] ⚡ Extracting & Analyzing Boot Partition...";
sleep 1;
dump_boot;
ui_print "  [1/4] 🚀 Flashing EXTREME++ 3.19 GHz Monster Kernel Image...";
write_boot;
ui_print "  [1/4] ✅ Boot Image Applied Flawlessly!";
ui_print " ";
sleep 1;

## vendor_boot DTB install
ui_print "  [2/4] 📦 Analyzing Vendor Boot Partition...";
sleep 1;
BLOCK=\$VENDOR_BOOT_BLOCK;
block=\$VENDOR_BOOT_BLOCK;
IS_SLOT_DEVICE=auto;
is_slot_device=1;
RAMDISK_COMPRESSION=auto;
ramdisk_compression=auto;
PATCH_VBMETA_FLAG=auto;
patch_vbmeta_flag=0;

reset_ak;
dump_boot;
ui_print "  [2/4] 🏎️ Writing FakeDreamer Adreno 650 Undervolted DTB...";
write_boot;
ui_print "  [2/4] ✅ DTB & GPU Overclock/Undervolt Table Injected!";
ui_print " ";
sleep 1;

# Clean conflicting legacy service.d scripts from /data/adb (Fixes Poco logo freeze & bootloops)
ui_print "  [3/4] 🛡️ Verifying Storage & Purging Conflicting Scripts...";
sleep 1;
mount /data 2>/dev/null
if [ -d /data/adb ]; then
    ui_print "  [3/4] 🧹 Auto-purging conflicting legacy scripts from /data/adb...";
    rm -f /data/adb/service.d/00-extreme-performance.sh
    rm -f /data/adb/post-fs-data.d/00-extreme-props.sh
fi
ui_print "  [3/4] ✅ Subsystems Clean & Verified!";
ui_print " ";
sleep 1;

ui_print "  [4/4] ✨ Preserving OEM Display Calibrations & Finalizing...";
sleep 1;
ui_print " ";
ui_print " ══════════════════════════════════════════════";
ui_print "  🎉 Extreme++ Kernel (${OS_UPPER}) Flashed!  ";
ui_print "  🏎️ BMW Gaming Edition is Ready to Race!     ";
ui_print "  ⚡ 3.19 GHz Monster Peak Unlocked!           ";
ui_print "  🚀 Reboot and enjoy maximum smoothness!      ";
ui_print " ══════════════════════════════════════════════";
ui_print " ";
EOF

    # Package into flashable ZIP
    local DATE_TAG="$(date +'%d%b%Y_%H%M')"
    local ZIP_NAME="${ZIP_BASE}_${ZIP_SUFFIX}_${DATE_TAG}.zip"

    (
        cd "${AK_DIR}"
        zip -r9 "../${ZIP_NAME}" ./* -x .gitignore out/ ./*.zip > /dev/null
    )

    echo "[+] =========================================================="
    echo "[+] SUCCESS! ${OS_UPPER} package ready: ${ZIP_NAME}"
    echo "[+] =========================================================="
}

# ==============================================================================
# EXECUTE REQUESTED TARGET BUILDS
# ==============================================================================
if [ "$ROOT_MODE" == "noroot" ]; then
    echo "[*] Executing Pure Clean Non-Root Build..."
    sed -i '/CONFIG_KSU/d' "arch/arm64/configs/${DEFCONFIG}" 2>/dev/null || true
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 0
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 0
    fi
elif [ "$ROOT_MODE" == "ksu_no_susfs" ]; then
    echo "[*] Executing KowSU Multi-Manager (Standard / No SuSFS) Build..."
    inject_ksu_susfs
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 2
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 2
    fi
elif [ "$ROOT_MODE" == "ksu_susfs" ]; then
    echo "[*] Executing KowSU + SuSFS v2.3.0 Root Build..."
    inject_ksu_susfs
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 1
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 1
    fi
elif [ "$ROOT_MODE" == "finasu" ]; then
    echo "[*] Executing FinaSU (LyraVoid) Built-In + SuSFS v2.3.0 Build..."
    inject_finasu
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 3
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 3
    fi
elif [ "$ROOT_MODE" == "both" ]; then
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "🚀 DUAL BUILD REQUESTED: Compiling Pure Clean & KowSU + SuSFS!"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    sed -i '/CONFIG_KSU/d' "arch/arm64/configs/${DEFCONFIG}" 2>/dev/null || true
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 0
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 0
    fi
    inject_ksu_susfs
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 1
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 1
    fi
elif [ "$ROOT_MODE" == "all" ]; then
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "🚀 COMPLETE SUITE REQUESTED: Compiling ALL 3 Root Variants!"
    echo "   1. Pure Clean Base (No Root)"
    echo "   2. KowSU Multi-Manager (Standard / No SuSFS)"
    echo "   3. KowSU Multi-Manager + SuSFS v2.3.0"
    echo "   4. FinaSU (LyraVoid) Built-In + SuSFS v2.3.0"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    sed -i '/CONFIG_KSU/d' "arch/arm64/configs/${DEFCONFIG}" 2>/dev/null || true
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 0
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 0
    fi
    inject_ksu_susfs
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 2
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 2
    fi
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 1
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 1
    fi
    inject_finasu
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 3
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 3
    fi
fi

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "🎉 ALL REQUESTED EXTREME++ BUILDS COMPLETED SUCCESSFULLY!"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
exit 0
 from single-quoted printf).
    if grep -F 'obj-\$(CONFIG_KSU) += kernelsu/' drivers/Makefile >/dev/null 2>&1; then
        sed -i 's#obj-\\$(CONFIG_KSU) += kernelsu/#obj-$(CONFIG_KSU) += kernelsu/#g' drivers/Makefile
        echo "[+] Repaired broken kernelsu Makefile hook (literal \\$)."
    fi
    if ! grep -q 'obj-$(CONFIG_KSU).*kernelsu' drivers/Makefile; then
        printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> drivers/Makefile
        echo "[+] Hooked kernelsu/ into drivers/Makefile"
    fi
    if ! grep -q 'source "drivers/kernelsu/Kconfig"' drivers/Kconfig; then
        python3 - <<'PYEOF'
path = "drivers/Kconfig"
text = open(path).read()
needle = "endmenu"
idx = text.find(needle)
if idx == -1:
    raise SystemExit("drivers/Kconfig: endmenu anchor not found")
text = text[:idx] + 'source "drivers/kernelsu/Kconfig"\n' + text[idx:]
open(path, "w").write(text)
print("[+] Sourced drivers/kernelsu/Kconfig (before first endmenu)")
PYEOF
    fi
    # Copy FinaSU<->SUSFS compat shim into fs/ (always compiled, alongside fs/susfs.o)
    cp "finasu_susfs_compat.c" fs/finasu_susfs_compat.c
    if ! grep -q "finasu_susfs_compat.o" fs/Makefile; then
        printf '
obj-y += finasu_susfs_compat.o
' >> fs/Makefile
        echo "[+] Added finasu_susfs_compat.o to fs/Makefile"
    fi
    prepare_finasu_cert
    if [ -z "${FINASU_CERT_SIZE:-}" ] || [ -z "${FINASU_CERT_HASH:-}" ]; then
        echo "❌ [ERROR] FinaSU build requires FinaSU manager signing cert (size/hash)."
        exit 1
    fi
    echo "CONFIG_KSU=y" >> "arch/arm64/configs/${DEFCONFIG}"
    echo "[+] FinaSU setup finished."
}

# ------------------------------------------
# 4. Native FakeDreamer Adreno 650 Undervolt & Speed Bins (150MHz - 670MHz)
# ------------------------------------------
echo "[*] Applying Native FakeDreamer GPU Undervolt (150MHz - 670MHz) & Speed Bins..."
if [ -f "kona-v2-gpu.dtsi" ]; then
    cp -f kona-v2-gpu.dtsi arch/arm64/boot/dts/vendor/qcom/kona-v2-gpu.dtsi
    echo "[+] Copied FakeDreamer kona-v2-gpu.dtsi into kernel tree"
fi

cat > arch/arm64/boot/dts/vendor/qcom/kona-v2.1-gpu.dtsi << 'EOF'
&msm_gpu {
	qcom,chipid = <0x06050002>;
};
EOF
echo "[+] kona-v2.1-gpu.dtsi set to pure FakeDreamer chipid override"

# ------------------------------------------
# 5. Inject EXTREME+ Governor (Stock schedutil + EKM profiles)
# ------------------------------------------
echo "[*] Injecting stock-schedutil-based EXTREME+ Governor into kernel/sched/..."
if [ -f "cpufreq_extreme_plus.c" ]; then
    cp -f cpufreq_extreme_plus.c kernel/sched/cpufreq_extreme_plus.c
    echo "[+] Copied cpufreq_extreme_plus.c to kernel/sched/"
fi

if ! grep -q "cpufreq_extreme_plus.o" kernel/sched/Makefile; then
    echo 'obj-$(CONFIG_CPU_FREQ_GOV_EXTREME_PLUS) += cpufreq_extreme_plus.o' >> kernel/sched/Makefile
    echo "[+] Hooked cpufreq_extreme_plus.o into kernel/sched/Makefile"
fi

python3 -c '
path_kconfig = "drivers/cpufreq/Kconfig"
with open(path_kconfig, "r") as f:
    text = f.read()

gov_choice = """config CPU_FREQ_DEFAULT_GOV_EXTREME_PLUS
\tbool "extreme+"
\tdepends on SMP
\tselect CPU_FREQ_GOV_EXTREME_PLUS
\tselect CPU_FREQ_GOV_PERFORMANCE
\thelp
\t  Use the "extreme+" CPUFreq governor by default. It keeps the
\t  AstideLabs CAF/WALT schedutil algorithm and adds the EKM profile
\t  ceiling to all three clusters.
"""

gov_def = """config CPU_FREQ_GOV_EXTREME_PLUS
\tbool "\x27extreme+\x27 cpufreq policy governor"
\tdepends on CPU_FREQ && SMP
\tselect CPU_FREQ_GOV_SCHEDUTIL
\tselect CPU_FREQ_GOV_ATTR_SET
\tselect IRQ_WORK
\thelp
\t  Stock AstideLabs CAF/WALT schedutil algorithm with an EKM profile
\t  layer. Little, Gold and Prime all scale with stock schedutil;
\t  the selected profile only limits the maximum frequency.
"""

if "CPU_FREQ_GOV_EXTREME_PLUS" not in text:
    text = text.replace("config CPU_FREQ_DEFAULT_GOV_SCHEDUTIL", gov_choice + "\nconfig CPU_FREQ_DEFAULT_GOV_SCHEDUTIL")
    text = text.replace("config CPU_FREQ_GOV_SCHEDUTIL", gov_def + "\nconfig CPU_FREQ_GOV_SCHEDUTIL")
    with open(path_kconfig, "w") as f:
        f.write(text)
    print("✅ Injected EXTREME+ governor definitions into drivers/cpufreq/Kconfig")
else:
    print("ℹ️ EXTREME+ governor already in drivers/cpufreq/Kconfig")
'

# ------------------------------------------
# 5b. ZRAM ZSTD level 3
# ------------------------------------------
echo "[*] Switching ZRAM to ZSTD level 3 (LZO remains as vendor-ABI fallback)..."
if [ -f "apply-zram-zstd.py" ]; then
    python3 apply-zram-zstd.py
else
    echo "❌ [ERROR] apply-zram-zstd.py is missing."
    exit 1
fi

# ------------------------------------------
# 6. Apply Performance, EAS, Charging & VM Patches
# ------------------------------------------
if [ -f "apply-cpu-cap.py" ]; then
    echo "[*] Ensuring full-range 3.19 GHz Prime Core driver & DTS alignment..."
    python3 apply-cpu-cap.py 3187200
fi

if [ -f "apply-fastcharge-bypass.py" ]; then
    echo "[*] Applying safe PD/PPS Fast Charge & Thermal DTS Stepping patches..."
    python3 apply-fastcharge-bypass.py
fi

if [ -f "apply-bootloader-spoof.py" ]; then
    echo "[*] Applying bootloader spoofing kernel hooks..."
    python3 apply-bootloader-spoof.py . || true
fi

if [ -f "apply-eas-tuning.py" ]; then
    echo "[*] Applying EAS Energy Model & Capacity Margin Tuning..."
    python3 apply-eas-tuning.py arch/arm64/boot/dts/vendor/qcom/kona.dtsi || echo "⚠️ EAS tuning failed, continuing..."
fi

if [ -f "apply-vmscan-critical.py" ]; then
    echo "[*] Applying Critical Task Direct Reclaim Anti-Stutter Patch (Google ACK fix)..."
    python3 apply-vmscan-critical.py mm/vmscan.c || echo "⚠️ vmscan patch skipped"
fi

if [ -f "apply-millet-compat.py" ]; then
    echo "[*] Applying Xiaomi HyperOS 4 / MIUI Universal Millet Dual-ABI Compatibility Patch..."
    python3 apply-millet-compat.py . || echo "⚠️ Millet patch skipped"
fi

# Hardening fs/susfs.c against Clang -Wunused-variable / -Wunused-function when features are disabled
if [ -f "fs/susfs.c" ]; then
    echo "[*] Hardening fs/susfs.c against Clang -Wunused warnings..."
    python3 -c '
with open("fs/susfs.c", "r") as f:
    c = f.read()
c = c.replace("size_t copied_size = 0;", "size_t copied_size __maybe_unused = 0;")
c = c.replace("char *buf_ptr = NULL;", "char *buf_ptr __maybe_unused = NULL;")
c = c.replace("static int copy_config_to_buf", "static int __maybe_unused copy_config_to_buf")
with open("fs/susfs.c", "w") as f:
    f.write(c)
print("✅ Hardened fs/susfs.c with __maybe_unused annotations")
' || true
fi

if [ -f "fs/Makefile" ] && ! grep -q "CFLAGS_susfs.o" fs/Makefile; then
    echo "CFLAGS_susfs.o += -Wno-unused-variable -Wno-unused-function -Wno-unused-but-set-variable" >> fs/Makefile
    echo "[+] Added CFLAGS_susfs.o warning overrides to fs/Makefile"
fi


# ------------------------------------------
# 7. Clone AnyKernel3 Base Template (Clean AstideLabs / re-noroi / osm0sis)
# ------------------------------------------
echo "[*] Cloning clean AnyKernel3 base template..."
rm -rf anykernel_template
if ! git clone --depth=1 https://github.com/AstideLabs/AnyKernel3 -b kona anykernel_template; then
    echo "[!] Fallback to re-noroi AnyKernel3 (munch)..."
    if ! git clone --depth=1 https://github.com/re-noroi/anykernel3-test -b munch anykernel_template; then
        echo "[!] Fallback to osm0sis AnyKernel3..."
        git clone --depth=1 https://github.com/osm0sis/AnyKernel3 -b master anykernel_template
    fi
fi
rm -rf anykernel_template/.git
# Sanitize: Remove any lingering foreign trigger/flag files (*.dreamless, stale images/dtb)
find anykernel_template -type f -name "*.dreamless" -delete
rm -f anykernel_template/*.dreamless anykernel_template/*.img anykernel_template/*dtb*

# ==============================================================================
# MODULAR BUILD FUNCTION (HyperOS vs AOSP)
# ==============================================================================
build_target_os() {
    local OS="$1"
    local ROOT_TYPE="${2:-0}"
    local OS_UPPER=$(echo "$OS" | tr '[:lower:]' '[:upper:]')
    local ENABLE_KSU=0
    local ENABLE_SUSFS=0
    local ROOT_LABEL="Pure Clean Base"
    local ROOT_BANNER="Pure Clean Base (No Root)"
    local ZIP_SUFFIX="NoRoot"

    if [ "$ROOT_TYPE" == "1" ] || [ "$ROOT_TYPE" == "ksu_susfs" ]; then
        ENABLE_KSU=1
        ENABLE_SUSFS=1
        ROOT_LABEL="KowSU + SuSFS v2.3.0"
        ROOT_BANNER="KowSU + SuSFS v2.3.0 (Multi-Manager)"
        ZIP_SUFFIX="KowSU_SuSFS"
    elif [ "$ROOT_TYPE" == "2" ] || [ "$ROOT_TYPE" == "ksu_no_susfs" ]; then
        ENABLE_KSU=1
        ENABLE_SUSFS=0
        ROOT_LABEL="KowSU Multi-Manager (No SuSFS)"
        ROOT_BANNER="KowSU Multi-Manager (Clean / No SuSFS)"
        ZIP_SUFFIX="KowSU_NoSuSFS"
    elif [ "$ROOT_TYPE" == "3" ] || [ "$ROOT_TYPE" == "finasu" ]; then
        ENABLE_KSU=1
        ENABLE_SUSFS=2
        ROOT_LABEL="FinaSU (LyraVoid) + SuSFS"
        ROOT_BANNER="FinaSU + SuSFS (LyraVoid)"
        ZIP_SUFFIX="FinaSU_SuSFS"
    fi
    local OUT_DIR="${KERNEL_DIR}/out_${OS}"
    local MAKE_OPTS=(
        O="${OUT_DIR}"
        ARCH="${ARCH}"
        SUBARCH="${SUBARCH}"
        LLVM=1
        LLVM_IAS=1
        CC="ccache clang"
        HOSTCC="ccache clang"
        CROSS_COMPILE="${CROSS_COMPILE}"
        CROSS_COMPILE_ARM32="${CROSS_COMPILE_ARM32}"
    )
    # Embed FinaSU manager cert for FinaSU-manager compatibility on ALL rooted builds.
    # FinaSU uses slot 2 (KSU_EXPECTED_SIZE2/HASH2 + release flag); ReSukiSU/KowSU ignores those
    # and instead supports its custom PR-build slot (EXPECTED_PR_BUILD_SIZE/HASH), which is
    # cryptographically verified alongside all built-in manager certs.
    if [ -n "${FINASU_CERT_SIZE:-}" ] && [ -n "${FINASU_CERT_HASH:-}" ]; then
        if [ "$ROOT_TYPE" == "3" ] || [ "$ROOT_TYPE" == "finasu" ]; then
            MAKE_OPTS+=(KSU_EXPECTED_SIZE2="${FINASU_CERT_SIZE}" KSU_EXPECTED_HASH2="${FINASU_CERT_HASH}" KSU_SECOND_SIGNATURE_RELEASE=1)
        else
            MAKE_OPTS+=(KSU_EXPECTED_PR_BUILD_SIZE="${FINASU_CERT_SIZE}" KSU_EXPECTED_PR_BUILD_HASH="${FINASU_CERT_HASH}")
        fi
    fi
    # FinaSU driver also requires mandatory preinit runner
    if [ "$ROOT_TYPE" == "3" ] || [ "$ROOT_TYPE" == "finasu" ]; then
        MAKE_OPTS+=(KSU_REQUIRE_PREINIT=1)
    fi


    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "🔨 Starting Kernel Compilation for ${DEVICE_NAME} (Target: ${OS_UPPER} | ${ROOT_LABEL})"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

    rm -rf "${OUT_DIR}"
    mkdir -p "${OUT_DIR}"

    echo "[*] Generating Defconfig (${DEFCONFIG}) for ${OS_UPPER}..."
    make -j"${TOTAL_CORES}" "${MAKE_OPTS[@]}" "${DEFCONFIG}"

    # 1. Baseband-guard
    scripts/config --file "${OUT_DIR}/.config" -e BBG

    # 2. Adreno TrustZone GPU Devfreq Governor & Bus Monitor
    scripts/config --file "${OUT_DIR}/.config" \
        -e PM_DEVFREQ \
        -e DEVFREQ_GOV_SIMPLE_ONDEMAND \
        -e DEVFREQ_GOV_PERFORMANCE \
        -e DEVFREQ_GOV_POWERSAVE \
        -e DEVFREQ_GOV_USERSPACE \
        -e DEVFREQ_GOV_PASSIVE \
        -e DEVFREQ_GOV_QCOM_ADRENO_TZ \
        -e DEVFREQ_GOV_QCOM_GPUBW_MON \
        -e QCOM_KGSL \
        -e QCOM_KGSL_IOMMU \
        --set-str QCOM_ADRENO_DEFAULT_GOVERNOR "msm-adreno-tz"

    # 3. ZRAM/swap: ZSTD level 3 is the default. LZO/LZO-RLE stay
    #    compiled only as vendor-module ABI fallbacks, never as the default.
    scripts/config --file "${OUT_DIR}/.config" \
        -e ZRAM \
        -e CRYPTO_ZSTD \
        -e ZSTD_COMMON \
        -e ZSTD_COMPRESS \
        -e ZSTD_DECOMPRESS \
        -e ZRAM_DEF_COMP_ZSTD \
        -d ZRAM_DEF_COMP_LZO \
        -d ZRAM_DEF_COMP_LZORLE \
        -d ZRAM_DEF_COMP_LZ4 \
        -d ZRAM_DEF_COMP_LZ4HC \
        -d ZRAM_DEF_COMP_842

    # 4. Stock AstideLabs schedutil + EKM profile layer
    scripts/config --file "${OUT_DIR}/.config" \
        -e CPU_FREQ_GOV_SCHEDUTIL \
        -e CPU_FREQ_GOV_EXTREME_PLUS \
        -e CPU_FREQ_DEFAULT_GOV_EXTREME_PLUS \
        -d CPU_FREQ_DEFAULT_GOV_PERFORMANCE \
        -d CPU_FREQ_DEFAULT_GOV_SCHEDUTIL \
        --set-str CPU_FREQ_DEFAULT_GOV "extreme+"

    # 5. TCP BBR Congestion Control & Lightweight Gaming Tunables
    scripts/config --file "${OUT_DIR}/.config" \
        -e TCP_CONG_BBR \
        -e DEFAULT_BBR \
        --set-str DEFAULT_TCP_CONG "bbr" \
        -e NET_SCH_FQ \
        -e NET_SCH_FQ_CODEL \
        -d TASK_IO_ACCOUNTING \
        -d BLK_DEV_IO_TRACE \
        -d SCHEDSTATS \
        -d PROVE_LOCKING \
        -d LOCKDEP \
        -d LOCK_STAT \
        -d DEBUG_KMEMLEAK \
        -d DEBUG_PREEMPT

    # 6. Root Configuration (ksu_susfs vs ksu_no_susfs vs noroot)
    if [ "$ENABLE_KSU" -eq 1 ]; then
        if [ "$ENABLE_SUSFS" -eq 1 ]; then
            echo "[*] Injecting Full RKSU / KowSU + SuSFS v2.3.0 Configuration into ${OS_UPPER} .config..."
            scripts/config --file "${OUT_DIR}/.config" \
                -e KSU \
                -e KSU_SUSFS \
                -d KSU_TRACEPOINT_HOOK \
                -d KSU_MANUAL_HOOK \
                -e KSU_MULTI_MANAGER_SUPPORT \
                -e THREAD_INFO_IN_TASK \
                -e KSU_SUSFS_SUS_PATH \
                -e KSU_SUSFS_SUS_MOUNT \
                -e KSU_SUSFS_SUS_KSTAT \
                -e KSU_SUSFS_SPOOF_UNAME \
                -e KSU_SUSFS_ENABLE_LOG \
                -e KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS \
                -e KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG \
                -e KSU_SUSFS_OPEN_REDIRECT \
                -e KSU_SUSFS_SUS_MAP \
                -d KSU_DISABLE_MANAGER \
                -d KSU_DISABLE_POLICY
        elif [ "$ENABLE_SUSFS" -eq 2 ]; then
            echo "[*] Injecting FinaSU (LyraVoid) Tracepoint + SuSFS v2.3.0 Configuration into ${OS_UPPER} .config..."
            scripts/config --file "${OUT_DIR}/.config" \
                -e KSU \
                -e KPROBES \
                -e KALLSYMS_ALL \
                -e EXT4_FS \
                -e HEADERS_INSTALL \
                -e THREAD_INFO_IN_TASK \
                -e KSU_HOOK_TRACEPOINT \
                -d KSU_HOOK_SUSFS_INLINE \
                -e KSU_SUSFS \
                -e KSU_SUSFS_SUS_PATH \
                -e KSU_SUSFS_SUS_MOUNT \
                -e KSU_SUSFS_SUS_KSTAT \
                -e KSU_SUSFS_SPOOF_UNAME \
                -e KSU_SUSFS_ENABLE_LOG \
                -e KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS \
                -e KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG \
                -e KSU_SUSFS_OPEN_REDIRECT \
                -e KSU_SUSFS_SUS_MAP \
                -e KSU_DYNAMIC_MANAGER \
                -d KSU_DISABLE_MANAGER \
                -d KSU_DISABLE_POLICY
        else
            echo "[*] Injecting KowSU Multi-Manager (Standard / No SuSFS Features) Configuration into ${OS_UPPER} .config..."
            scripts/config --file "${OUT_DIR}/.config" \
                -e KSU \
                -e KSU_SUSFS \
                -d KSU_TRACEPOINT_HOOK \
                -d KSU_MANUAL_HOOK \
                -e KSU_MULTI_MANAGER_SUPPORT \
                -e THREAD_INFO_IN_TASK \
                -d KSU_SUSFS_SUS_PATH \
                -d KSU_SUSFS_SUS_MOUNT \
                -d KSU_SUSFS_SUS_KSTAT \
                -d KSU_SUSFS_SPOOF_UNAME \
                -d KSU_SUSFS_ENABLE_LOG \
                -d KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS \
                -d KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG \
                -d KSU_SUSFS_OPEN_REDIRECT \
                -d KSU_SUSFS_SUS_MAP \
                -d KSU_DISABLE_MANAGER \
                -d KSU_DISABLE_POLICY
        fi
    else
        echo "[*] Disabling embedded KSU for Pure Clean Kernel (${OS_UPPER})..."
        scripts/config --file "${OUT_DIR}/.config" \
            -d KSU \
            -d KSU_SUSFS \
            -d KSU_TRACEPOINT_HOOK \
            -d KSU_MANUAL_HOOK \
            -d KSU_MULTI_MANAGER_SUPPORT
        sed -i '/CONFIG_KSU/d' "${OUT_DIR}/.config" 2>/dev/null || true
    fi

    # 7. Target-Specific Kernel Subsystems & Settings
    local LOCALVER
    local TITLE
    local ZIP_BASE
    local OS_BADGE

    if [ "$OS" == "hyperos" ]; then
        echo "[*] Injecting Xiaomi HyperOS / HyperOS 4 Subsystems..."
        LOCALVER="-Extreme++Gaming-HyperOS-BMW"
        TITLE="Extreme++Gaming BMW Edition [HyperOS] | POCO F4 (munch)"
        ZIP_BASE="EXTREME++Gaming_BMW_Edition_HyperOS"
        OS_BADGE="HyperOS 4 / HyperOS (Android 13–17)"

        scripts/config --file "${OUT_DIR}/.config" \
            --set-str STATIC_USERMODEHELPER_PATH /system/bin/micd \
            -e PERF_CRITICAL_RT_TASK \
            -e SF_BINDER \
            -e OVERLAY_FS \
            -e MIGT \
            -e MIGT_ENERGY_MODEL \
            -e MIHW \
            -e PACKAGE_RUNTIME_INFO \
            -e BINDER_OPT \
            -e KPERFEVENTS \
            -e PERF_HUMANTASK \
            -d LTO_CLANG \
            -e LTO_NONE \
            -d SHADOW_CALL_STACK \
            -e XIAOMI_MIUI \
            -d MI_MEMORY_SYSFS \
            -e TASK_DELAY_ACCT \
            -e MIUI_ZRAM_MEMORY_TRACKING \
            -e PERF_HELPER \
            -e BOOTUP_RECLAIM \
            -e MI_RECLAIM \
            -e RTMM \
            -e MILLET_CGROUP \
            -e MILLET_SIG \
            -e MILLET_BINDER \
            -e MILLET_PKG \
            -e MILLET_BINDER_GKI \
            -e MILLET_CORE \
            -e MILLET_HS \
            -e BINDER_PRIO \
            -d REKERNEL \
            -d REKERNEL_NETWORK \
            -d LTO_CLANG_THIN -d CFI_CLANG
    else
        echo "[*] Injecting Clean AOSP Subsystems (Android 16 & 17 Tested & Verified)..."
        LOCALVER="-Extreme++Gaming-AOSP-BMW"
        TITLE="Extreme++Gaming BMW Edition [AOSP A16/A17] | POCO F4 (munch)"
        ZIP_BASE="EXTREME++Gaming_BMW_Edition_AOSP"
        OS_BADGE="AOSP Custom ROMs (Android 13–17 / A16 & A17 Tested)"

        scripts/config --file "${OUT_DIR}/.config" \
            --set-str STATIC_USERMODEHELPER_PATH "" \
            -d XIAOMI_MIUI \
            -d MIGT \
            -d MIGT_ENERGY_MODEL \
            -d MIHW \
            -d SF_BINDER \
            -d RTMM \
            -d BOOTUP_RECLAIM \
            -d MI_RECLAIM \
            -d PERF_HELPER \
            -d PERF_HUMANTASK \
            -d PERF_CRITICAL_RT_TASK \
            -d MILLET_CGROUP \
            -d MILLET_SIG \
            -d MILLET_BINDER \
            -d MILLET_PKG \
            -d MILLET_BINDER_GKI \
            -d MILLET_CORE \
            -d MILLET_HS \
            -d BINDER_PRIO \
            -d PACKAGE_RUNTIME_INFO \
            -d BINDER_OPT \
            -d MIUI_ZRAM_MEMORY_TRACKING \
            -d MI_MEMORY_SYSFS \
            -e OVERLAY_FS \
            -e REKERNEL \
            -e REKERNEL_NETWORK \
            -d LTO_CLANG \
            -e LTO_NONE \
            -d SHADOW_CALL_STACK \
            -d LTO_CLANG_THIN -d CFI_CLANG
    fi

    scripts/config --file "${OUT_DIR}/.config" --set-str LOCALVERSION "${LOCALVER}"
    rm -f "${OUT_DIR}/include/config/kernel.release"
    make -j"${TOTAL_CORES}" "${MAKE_OPTS[@]}" olddefconfig

    # ZRAM must use ZSTD, not the legacy LZO/LZO-RLE default. LZO symbols
    # remain available only for stock vendor-module ABI compatibility.
    if ! grep -q '^CONFIG_ZRAM=y' "${OUT_DIR}/.config" ||
       ! grep -q '^CONFIG_CRYPTO_ZSTD=y' "${OUT_DIR}/.config" ||
       ! grep -q '^CONFIG_ZSTD_COMPRESS=y' "${OUT_DIR}/.config" ||
       ! grep -q '^CONFIG_ZSTD_DECOMPRESS=y' "${OUT_DIR}/.config" ||
       ! grep -q '^CONFIG_ZRAM_DEF_COMP_ZSTD=y' "${OUT_DIR}/.config"; then
        echo "❌ [ERROR] ZSTD ZRAM support was not enabled."
        grep '^CONFIG_\(CRYPTO_ZSTD\|ZSTD_\|ZRAM_DEF_COMP\)' "${OUT_DIR}/.config" || true
        exit 1
    fi
    if grep -q '^CONFIG_ZRAM_DEF_COMP_\(LZO\|LZORLE\|LZ4\|LZ4HC\|842\)=y' "${OUT_DIR}/.config"; then
        echo "❌ [ERROR] A legacy ZRAM compressor is still selected as default."
        grep '^CONFIG_ZRAM_DEF_COMP' "${OUT_DIR}/.config" || true
        exit 1
    fi
    if ! grep -q 'compression_level' crypto/zstd.c ||
       ! grep -q 'ZSTD_MAX_SAFE_LEVEL' crypto/zstd.c ||
       ! grep -q 'ZSTD_DEF_LEVEL[[:space:]]*3' crypto/zstd.c; then
        echo "❌ [ERROR] ZSTD level-3 tunable or max-level workspace guard was not applied."
        exit 1
    fi

    # EXTREME+ must always be the active default governor on boot.
    # 4.19 selects the default through this Kconfig choice; it does not
    # define a CONFIG_CPU_FREQ_DEFAULT_GOV string.
    if ! grep -q '^CONFIG_CPU_FREQ_GOV_EXTREME_PLUS=y' "${OUT_DIR}/.config" ||
       ! grep -q '^CONFIG_CPU_FREQ_DEFAULT_GOV_EXTREME_PLUS=y' "${OUT_DIR}/.config"; then
        echo "❌ [ERROR] EXTREME+ is not configured as the active default governor on boot."
        grep '^CONFIG_CPU_FREQ_DEFAULT_GOV' "${OUT_DIR}/.config" || true
        exit 1
    fi

    # FinaSU must be built-in (Tracepoint backend) with SUSFS enabled.
    if [ "$ROOT_TYPE" == "3" ] || [ "$ROOT_TYPE" == "finasu" ]; then
        for sym in CONFIG_KSU CONFIG_KPROBES CONFIG_KALLSYMS_ALL CONFIG_KSU_HOOK_TRACEPOINT CONFIG_KSU_SUSFS; do
            if ! grep -qx "${sym}=y" "${OUT_DIR}/.config"; then
                echo "❌ [ERROR] FinaSU requires ${sym}=y (check .config after olddefconfig)."
                grep '^CONFIG_\(KSU\|KPROBES\|KALLSYMS_ALL\)' "${OUT_DIR}/.config" || true
                exit 1
            fi
        done
        echo "✅ FinaSU config gate passed (KSU=y Tracepoint + SUSFS; manager cert slot2 size: ${FINASU_CERT_SIZE})"
    fi

    # 7b. FinaSU preinit runner needs UAPI headers in the objtree.
    if [ "$ROOT_TYPE" == "3" ] || [ "$ROOT_TYPE" == "finasu" ]; then
        echo "[*] Installing UAPI headers for FinaSU preinit (headers_install)..."
        make -j"${TOTAL_CORES}" "${MAKE_OPTS[@]}" headers_install
    fi

    # 8. Compile Master DTB Table & DTBO
    echo "[*] Compiling ${OS_UPPER} Master DTB Table & DTBO Image..."
    make -j"${TOTAL_CORES}" "${MAKE_OPTS[@]}" dtbs dtbo.img dtb

    # 9. Compile Master Kernel Image
    echo "[*] Compiling ${OS_UPPER} Master Kernel Image (3.19 GHz Monster Peak)..."
    make -j"${TOTAL_CORES}" "${MAKE_OPTS[@]}" Image

    if [ ! -f "${OUT_DIR}/arch/arm64/boot/Image" ]; then
        echo "❌ [ERROR] ${OS_UPPER} Master Kernel Image did NOT compile!"
        exit 1
    fi
    echo "✅ [SUCCESS] ${OS_UPPER} Image compiled successfully ($(du -h "${OUT_DIR}/arch/arm64/boot/Image" | cut -f1))"

    # 10. AnyKernel3 Packaging for Target
    local AK_DIR="${KERNEL_DIR}/anykernel_${OS}"
    rm -rf "${AK_DIR}"
    cp -r anykernel_template "${AK_DIR}"
    # Safety cleanup: Ensure zero unwanted trigger/dreamless files exist in the flashable zip
    find "${AK_DIR}" -type f -name "*.dreamless" -delete
    rm -f "${AK_DIR}"/*.dreamless "${AK_DIR}"/*.img "${AK_DIR}"/dtb*

    cp "${OUT_DIR}/arch/arm64/boot/Image" "${AK_DIR}/Image"
    if [ -f "${OUT_DIR}/arch/arm64/boot/dtb" ]; then
        cp "${OUT_DIR}/arch/arm64/boot/dtb" "${AK_DIR}/dtb"
    elif [ -f "${OUT_DIR}/arch/arm64/boot/dtb.img" ]; then
        cp "${OUT_DIR}/arch/arm64/boot/dtb.img" "${AK_DIR}/dtb"
    else
        cat ${OUT_DIR}/arch/arm64/boot/dts/vendor/qcom/*.dtb > "${AK_DIR}/dtb"
    fi

    # anykernel.sh for target
    cat > "${AK_DIR}/anykernel.sh" << EOF
### AnyKernel3 Ramdisk Mod Script
## EXTREME++ ${OS_UPPER} Kernel for POCO F4 (munch) - BMW Edition

properties() { '
kernel.string=${TITLE}
do.devicecheck=0
do.modules=0
do.systemless=1
do.cleanup=1
do.cleanuponabort=0
device.name1=munch
device.name2=munchin
device.name3=POCO F4
device.name4=22021211RG
device.name5=22021211RI
supported.versions=13-17
'; }

# -------------------------------------------------------------
# Dynamic Block Partition Detection
# -------------------------------------------------------------
if [ -e /dev/block/bootdevice/by-name/boot ] || [ -e /dev/block/bootdevice/by-name/boot_a ]; then
    BOOT_BLOCK=/dev/block/bootdevice/by-name/boot;
    VENDOR_BOOT_BLOCK=/dev/block/bootdevice/by-name/vendor_boot;
elif [ -e /dev/block/by-name/boot ] || [ -e /dev/block/by-name/boot_a ]; then
    BOOT_BLOCK=/dev/block/by-name/boot;
    VENDOR_BOOT_BLOCK=/dev/block/bootdevice/by-name/vendor_boot;
else
    BOOT_BLOCK=boot;
    VENDOR_BOOT_BLOCK=vendor_boot;
fi

# Universal Shell Variables (Both UPPERCASE and lowercase for 100% AK3 compatibility)
BLOCK=\$BOOT_BLOCK;
block=\$BOOT_BLOCK;
IS_SLOT_DEVICE=auto;
is_slot_device=1;
RAMDISK_COMPRESSION=auto;
ramdisk_compression=auto;
PATCH_VBMETA_FLAG=auto;
patch_vbmeta_flag=0;
NO_BLOCK_DISPLAY=1;
no_block_display=1;

# Import AnyKernel core methods & setup
. tools/ak3-core.sh;

# =============================================================
# EXTREME++ CYBERPUNK BANNER & SYSTEM METADATA
# =============================================================
ui_print " ";
ui_print " ══════════════════════════════════════════════";
ui_print "   ______      __                              ";
ui_print "  / ____/  __ / /_ _____ ___   ____ ___ ___    ";
ui_print " / __/ | |/_// __// ___// _ \\ / __ '__// _ \\   ";
ui_print "/ /___ _>  < / /_ / /   /  __// / / / /  __/   ";
ui_print "\\____//_/|_| \\__//_/    \\___//_/ /_/ / \\___/   ";
ui_print "                 [ + + ]                       ";
ui_print " ══════════════════════════════════════════════";
ui_print "  🏎️  EDITION : BMW Gaming Edition (${OS_UPPER}) ";
ui_print "  👑  AUTHOR  : Extreme++ by @pandey_ji_8      ";
ui_print "  📱  DEVICE  : POCO F4 (munch) | ${OS_UPPER}  ";
ui_print "  ⚡  CLOCK   : 3.19 GHz Unlocked Monster Peak ";
ui_print "  🚀  PROFILES: In-Kernel Dynamic Switcher     ";
ui_print "  🛡️  ROOT    : ${ROOT_BANNER} ";
ui_print " ══════════════════════════════════════════════";
ui_print " ";
sleep 1;

# =============================================================
# 4-STAGE FLASHING ANIMATION & INSTALLATION PROGRESS
# =============================================================
ui_print "  [1/4] ⚡ Extracting & Analyzing Boot Partition...";
sleep 1;
dump_boot;
ui_print "  [1/4] 🚀 Flashing EXTREME++ 3.19 GHz Monster Kernel Image...";
write_boot;
ui_print "  [1/4] ✅ Boot Image Applied Flawlessly!";
ui_print " ";
sleep 1;

## vendor_boot DTB install
ui_print "  [2/4] 📦 Analyzing Vendor Boot Partition...";
sleep 1;
BLOCK=\$VENDOR_BOOT_BLOCK;
block=\$VENDOR_BOOT_BLOCK;
IS_SLOT_DEVICE=auto;
is_slot_device=1;
RAMDISK_COMPRESSION=auto;
ramdisk_compression=auto;
PATCH_VBMETA_FLAG=auto;
patch_vbmeta_flag=0;

reset_ak;
dump_boot;
ui_print "  [2/4] 🏎️ Writing FakeDreamer Adreno 650 Undervolted DTB...";
write_boot;
ui_print "  [2/4] ✅ DTB & GPU Overclock/Undervolt Table Injected!";
ui_print " ";
sleep 1;

# Clean conflicting legacy service.d scripts from /data/adb (Fixes Poco logo freeze & bootloops)
ui_print "  [3/4] 🛡️ Verifying Storage & Purging Conflicting Scripts...";
sleep 1;
mount /data 2>/dev/null
if [ -d /data/adb ]; then
    ui_print "  [3/4] 🧹 Auto-purging conflicting legacy scripts from /data/adb...";
    rm -f /data/adb/service.d/00-extreme-performance.sh
    rm -f /data/adb/post-fs-data.d/00-extreme-props.sh
fi
ui_print "  [3/4] ✅ Subsystems Clean & Verified!";
ui_print " ";
sleep 1;

ui_print "  [4/4] ✨ Preserving OEM Display Calibrations & Finalizing...";
sleep 1;
ui_print " ";
ui_print " ══════════════════════════════════════════════";
ui_print "  🎉 Extreme++ Kernel (${OS_UPPER}) Flashed!  ";
ui_print "  🏎️ BMW Gaming Edition is Ready to Race!     ";
ui_print "  ⚡ 3.19 GHz Monster Peak Unlocked!           ";
ui_print "  🚀 Reboot and enjoy maximum smoothness!      ";
ui_print " ══════════════════════════════════════════════";
ui_print " ";
EOF

    # Package into flashable ZIP
    local DATE_TAG="$(date +'%d%b%Y_%H%M')"
    local ZIP_NAME="${ZIP_BASE}_${ZIP_SUFFIX}_${DATE_TAG}.zip"

    (
        cd "${AK_DIR}"
        zip -r9 "../${ZIP_NAME}" ./* -x .gitignore out/ ./*.zip > /dev/null
    )

    echo "[+] =========================================================="
    echo "[+] SUCCESS! ${OS_UPPER} package ready: ${ZIP_NAME}"
    echo "[+] =========================================================="
}

# ==============================================================================
# EXECUTE REQUESTED TARGET BUILDS
# ==============================================================================
if [ "$ROOT_MODE" == "noroot" ]; then
    echo "[*] Executing Pure Clean Non-Root Build..."
    sed -i '/CONFIG_KSU/d' "arch/arm64/configs/${DEFCONFIG}" 2>/dev/null || true
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 0
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 0
    fi
elif [ "$ROOT_MODE" == "ksu_no_susfs" ]; then
    echo "[*] Executing KowSU Multi-Manager (Standard / No SuSFS) Build..."
    inject_ksu_susfs
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 2
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 2
    fi
elif [ "$ROOT_MODE" == "ksu_susfs" ]; then
    echo "[*] Executing KowSU + SuSFS v2.3.0 Root Build..."
    inject_ksu_susfs
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 1
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 1
    fi
elif [ "$ROOT_MODE" == "finasu" ]; then
    echo "[*] Executing FinaSU (LyraVoid) Built-In + SuSFS v2.3.0 Build..."
    inject_finasu
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 3
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 3
    fi
elif [ "$ROOT_MODE" == "both" ]; then
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "🚀 DUAL BUILD REQUESTED: Compiling Pure Clean & KowSU + SuSFS!"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    sed -i '/CONFIG_KSU/d' "arch/arm64/configs/${DEFCONFIG}" 2>/dev/null || true
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 0
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 0
    fi
    inject_ksu_susfs
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 1
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 1
    fi
elif [ "$ROOT_MODE" == "all" ]; then
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "🚀 COMPLETE SUITE REQUESTED: Compiling ALL 3 Root Variants!"
    echo "   1. Pure Clean Base (No Root)"
    echo "   2. KowSU Multi-Manager (Standard / No SuSFS)"
    echo "   3. KowSU Multi-Manager + SuSFS v2.3.0"
    echo "   4. FinaSU (LyraVoid) Built-In + SuSFS v2.3.0"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    sed -i '/CONFIG_KSU/d' "arch/arm64/configs/${DEFCONFIG}" 2>/dev/null || true
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 0
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 0
    fi
    inject_ksu_susfs
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 2
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 2
    fi
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 1
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 1
    fi
    inject_finasu
    if [ "$TARGET_OS" == "hyperos" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "hyperos" 3
    fi
    if [ "$TARGET_OS" == "aosp" ] || [ "$TARGET_OS" == "both" ]; then
        build_target_os "aosp" 3
    fi
fi

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "🎉 ALL REQUESTED EXTREME++ BUILDS COMPLETED SUCCESSFULLY!"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
exit 0
