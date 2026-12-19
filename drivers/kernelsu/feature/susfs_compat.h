#ifndef __KSU_H_SUSFS_COMPAT
#define __KSU_H_SUSFS_COMPAT

/*
 * Glue between KernelSU-Next (legacy branch) and the in-tree SUSFS 1.5.9
 * implementation (fs/susfs.c, include/linux/susfs*.h).
 */

#include <linux/types.h>

#ifdef CONFIG_KSU_SUSFS
void susfs_cache_sids(void);
void susfs_on_post_fs_data(void);
bool susfs_is_system_process_umount_enabled(void);
bool susfs_is_zygote_cred(const struct cred *cred);
int ksu_handle_prctl(int option, unsigned long arg2, unsigned long arg3,
		     unsigned long arg4, unsigned long arg5);
#else
static inline void susfs_cache_sids(void) { }
static inline void susfs_on_post_fs_data(void) { }
#endif

#endif
