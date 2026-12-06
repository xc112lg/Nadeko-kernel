/* SPDX-License-Identifier: GPL-2.0 */
/*
 * Minimal mmap_lock helpers (4.19 still names the lock mmap_sem); only
 * what the backported BPF stackmap code needs.
 */
#ifndef _LINUX_MMAP_LOCK_H
#define _LINUX_MMAP_LOCK_H

#include <linux/mm_types.h>
#include <linux/rwsem.h>

static inline bool mmap_read_trylock_non_owner(struct mm_struct *mm)
{
	if (down_read_trylock(&mm->mmap_sem)) {
		rwsem_release(&mm->mmap_sem.dep_map, 1, _RET_IP_);
		return true;
	}
	return false;
}

static inline void mmap_read_unlock_non_owner(struct mm_struct *mm)
{
	up_read_non_owner(&mm->mmap_sem);
}

#endif /* _LINUX_MMAP_LOCK_H */
