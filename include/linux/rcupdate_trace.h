/* SPDX-License-Identifier: GPL-2.0+ */
/*
 * RCU-tasks-trace shim for the BPF backport.
 *
 * Tasks-trace RCU protects *sleepable* BPF programs only, and those can only
 * be attached through trampolines (fentry/fexit/LSM), which this arm64 4.19
 * tree does not support (arch_prepare_bpf_trampoline() returns -ENOTSUPP).
 * With no sleepable programs, ordinary RCU gives the same guarantees, so
 * map the API onto it.
 */
#ifndef __LINUX_RCUPDATE_TRACE_H
#define __LINUX_RCUPDATE_TRACE_H

#include <linux/rcupdate.h>

static inline void rcu_read_lock_trace(void) { rcu_read_lock(); }
static inline void rcu_read_unlock_trace(void) { rcu_read_unlock(); }
static inline int rcu_read_lock_trace_held(void) { return rcu_read_lock_held(); }

#define call_rcu_tasks_trace(head, func) call_rcu(head, func)
#define synchronize_rcu_tasks_trace() synchronize_rcu()
#define rcu_barrier_tasks_trace() rcu_barrier()

#endif /* __LINUX_RCUPDATE_TRACE_H */
