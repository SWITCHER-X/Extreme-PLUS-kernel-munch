#!/usr/bin/env python3
"""FinaSU v2.2.2 4.19 SELinux compat: map 5.10+ selinux_state.policy to 4.19 ss->policydb."""
import pathlib


def replace_once(path, old, new, label):
    p = pathlib.Path(path)
    t = p.read_text()
    if old not in t:
        raise SystemExit("[!] FinaSU 4.19 SELinux compat anchor not found: " + label)
    p.write_text(t.replace(old, new, 1))
    print("[+] " + label)


# 1. Extend 4.19 struct selinux_state with FinaSU's shadow policy + mutex.
p = pathlib.Path("security/selinux/include/security.h")
t = p.read_text()
if "#include <linux/mutex.h>" not in t:
    needle = "#include <linux/workqueue.h>"
    if needle not in t:
        raise SystemExit("[!] security.h include anchor not found")
    t = t.replace(needle, needle + "\n#include <linux/mutex.h>", 1)
anchor = "} __randomize_layout;"
if anchor not in t:
    raise SystemExit("[!] security.h struct selinux_state anchor not found")
if "struct selinux_policy *policy;" not in t:
    t = t.replace(anchor, "\n#ifdef CONFIG_KSU\n\tstruct selinux_policy *policy;\n\tstruct mutex policy_mutex;\n#endif\n" + anchor, 1)
p.write_text(t)
print("[+] Added FinaSU 4.19 compat fields to struct selinux_state")

# 2. Define struct selinux_policy for < 5.10 in FinaSU's sepolicy.h.
p = pathlib.Path("FinaSU/kernel/selinux/sepolicy.h")
t = p.read_text()
anchor = '#include "ss/policydb.h"'
if anchor not in t:
    raise SystemExit("[!] FinaSU sepolicy.h include anchor not found")
if "struct selinux_policy {" not in t:
    addition = """
#include <linux/version.h>
#include "ss/sidtab.h"

#if LINUX_VERSION_CODE < KERNEL_VERSION(5, 10, 0)
/* 4.19 compat: FinaSU expects a replaceable struct selinux_policy pointer. */
struct selinux_policy {
\tstruct policydb policydb;
\tstruct sidtab *sidtab;
\tu32 latest_granting;
};
void ksu_sync_shadow_policy(void);
void ksu_commit_shadow_policy(struct selinux_policy *pol, struct selinux_policy *old_pol);
#endif
"""
    t = t.replace(anchor, anchor + addition, 1)
p.write_text(t)
print("[+] Defined struct selinux_policy for 4.19 in FinaSU sepolicy.h")

# 3. Duplicate from the live 4.19 policydb and add shadow/commit helpers.
replace_once(
    "FinaSU/kernel/selinux/sepolicy.c",
    "    ret = policydb_write(&old_pol->policydb, &fp);",
    """#if LINUX_VERSION_CODE >= KERNEL_VERSION(5, 10, 0)
    ret = policydb_write(&old_pol->policydb, &fp);
#else
    read_lock(&selinux_state.ss->policy_rwlock);
    ret = policydb_write(&selinux_state.ss->policydb, &fp);
    read_unlock(&selinux_state.ss->policy_rwlock);
#endif""",
    "FinaSU sepolicy.c dup from live 4.19 policydb",
)
p = pathlib.Path("FinaSU/kernel/selinux/sepolicy.c")
t = p.read_text()
if "ksu_sync_shadow_policy(void)" not in t.split("\n")[-1] and "ksu_sync_shadow_policy(void)\n{" not in t:
    t += """
#if LINUX_VERSION_CODE < KERNEL_VERSION(5, 10, 0)
/* 4.19 compat: maintain a FinaSU-style RCU shadow of the live policydb. */
void ksu_sync_shadow_policy(void)
{
\tstruct selinux_policy *shadow;
\tstruct selinux_policy *old;

\tshadow = kzalloc(sizeof(*shadow), GFP_KERNEL);
\tif (!shadow)
\t\treturn;
\tread_lock(&selinux_state.ss->policy_rwlock);
\tshadow->sidtab = selinux_state.ss->sidtab;
\tshadow->latest_granting = selinux_state.ss->latest_granting;
\tread_unlock(&selinux_state.ss->policy_rwlock);

\told = rcu_dereference(selinux_state.policy);
\trcu_assign_pointer(selinux_state.policy, shadow);
\tsynchronize_rcu();
\tif (old)
\t\tksu_destroy_sepolicy(old);
}

void ksu_commit_shadow_policy(struct selinux_policy *pol, struct selinux_policy *old_pol)
{
\tstruct policydb old_pb;

\tmemcpy(&old_pb, &selinux_state.ss->policydb, sizeof(old_pb));
\twrite_lock_irq(&selinux_state.ss->policy_rwlock);
\tmemcpy(&selinux_state.ss->policydb, &pol->policydb, sizeof(old_pb));
\tselinux_state.ss->latest_granting = pol->latest_granting;
\twrite_unlock_irq(&selinux_state.ss->policy_rwlock);

\trcu_assign_pointer(selinux_state.policy, pol);
\tsynchronize_rcu();
\tpolicydb_destroy(&old_pb);
\tif (old_pol)
\t\tksu_destroy_sepolicy(old_pol);
}
#endif
"""
p.write_text(t)
print("[+] Added 4.19 shadow/commit helpers to FinaSU sepolicy.c")

# 4. Serialize with selinuxfs mutex and commit modified policy to live 4.19 policydb.
p = pathlib.Path("FinaSU/kernel/selinux/rules.c")
t = p.read_text()
anchor = '#include "xfrm.h"'
if anchor not in t:
    raise SystemExit("[!] FinaSU rules.c include anchor not found")
if "ksu_lock_policy_all(void)" not in t:
    helper = """
#if LINUX_VERSION_CODE < KERNEL_VERSION(5, 10, 0)
#include <linux/mount.h>
extern struct vfsmount *selinuxfs_mount;
struct ksu_selinux_fs_info_compat {
\tstruct mutex mutex;
};
static inline void ksu_lock_legacy_sel(void)
{
\tstruct ksu_selinux_fs_info_compat *fsi = selinuxfs_mount->mnt_sb->s_fs_info;
\tmutex_lock(&fsi->mutex);
}
static inline void ksu_unlock_legacy_sel(void)
{
\tstruct ksu_selinux_fs_info_compat *fsi = selinuxfs_mount->mnt_sb->s_fs_info;
\tmutex_unlock(&fsi->mutex);
}
static void ksu_lock_policy_all(void)
{
\tstatic bool initialized;

\tksu_lock_legacy_sel();
\tif (!initialized) {
\t\tmutex_init(&selinux_state.policy_mutex);
\t\tinitialized = true;
\t}
\tmutex_lock(&selinux_state.policy_mutex);
\tksu_sync_shadow_policy();
}
static void ksu_unlock_policy_all(void)
{
\tmutex_unlock(&selinux_state.policy_mutex);
\tksu_unlock_legacy_sel();
}
#endif
"""
    t = t.replace(anchor, anchor + helper, 1)
lock_old = "    mutex_lock(&selinux_state.policy_mutex);"
unlock_old = "    mutex_unlock(&selinux_state.policy_mutex);"
commit_old = """    rcu_assign_pointer(selinux_state.policy, pol);
    synchronize_rcu();
    ksu_destroy_sepolicy(old_pol);"""
if t.count(lock_old) != 2 or t.count(unlock_old) != 2 or t.count(commit_old) != 2:
    raise SystemExit("[!] FinaSU rules.c 4.19 lock/commit anchors count mismatch")
t = t.replace(lock_old, "    ksu_lock_policy_all();")
t = t.replace(unlock_old, "    ksu_unlock_policy_all();")
t = t.replace(commit_old, "    ksu_commit_shadow_policy(pol, old_pol);")
p.write_text(t)
print("[+] Patched FinaSU rules.c for 4.19 policy lock and live policydb commit")
