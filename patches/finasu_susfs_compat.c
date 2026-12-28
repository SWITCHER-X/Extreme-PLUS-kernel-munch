/* SPDX-License-Identifier: GPL-2.0 */
/*
 * FinaSU <-> AstideLabs SUSFS v2.3.0 compatibility shim.
 *
 * Provides weak stub definitions for KernelSU-side symbols that
 * AstideLabs' fs/susfs.c expects but FinaSU's driver may not define.
 * FinaSU's strong definitions (in extension/susfs.o, now compiled
 * because obj-y += kernelsu/ is correctly written to drivers/Makefile)
 * override these weak stubs at link time.
 *
 * This shim is only linked for the `finasu` root variant.
 */

#include <linux/cred.h>
#include <linux/sched.h>
#include <linux/security.h>
#include <linux/fs.h>

/* SUSFS v2.3.0 contract symbols expected by fs/susfs.c.
 * All are __attribute__((weak)) so FinaSU's strong definitions win. */

/* SID/security symbols */
__attribute__((weak)) unsigned int susfs_ksu_sid = 0;
__attribute__((weak)) unsigned int susfs_priv_app_sid = 0;
__attribute__((weak)) bool susfs_is_current_ksu_domain(void) { return false; }

/* SELinux setup symbol */
__attribute__((weak)) void setup_selinux(const char *domain, struct cred *cred) { }

/* ksu_cred pointer */
__attribute__((weak)) struct cred *ksu_cred = NULL;

/* ksu_handle_* hooks - FinaSU's extension/susfs.c defines many of these
 * as strong symbols; weak stubs cover the rest. */
__attribute__((weak)) int ksu_handle_input_handle_event(void) { return 0; }
__attribute__((weak)) bool ksu_is_input_hook_enabled(void) { return false; }
__attribute__((weak)) int ksu_handle_vfs_fstat(void) { return 0; }
__attribute__((weak)) bool __ksu_is_allow_uid_for_current(void) { return false; }
__attribute__((weak)) int ksu_handle_stat(void) { return 0; }
__attribute__((weak)) int ksu_handle_execveat_sucompat(void) { return 0; }
__attribute__((weak)) int ksu_handle_post_execveat_sucompat(void) { return 0; }
__attribute__((weak)) int ksu_handle_execveat(void) { return 0; }
__attribute__((weak)) bool ksu_is_init_rc_hook_enabled(void) { return false; }
__attribute__((weak)) bool ksu_su_compat_enabled(void) { return false; }
__attribute__((weak)) ssize_t ksu_handle_sys_read(void) { return 0; }
__attribute__((weak)) int ksu_handle_faccessat(void) { return 0; }
__attribute__((weak)) int ksu_handle_sys_reboot(void) { return 0; }
__attribute__((weak)) int ksu_handle_setresuid(void) { return 0; }
